mod chains;
mod csr;
mod distance;
mod fixture;
mod forest;
mod intervals;
mod residual;
mod resource;
mod simd;

pub use chains::{ChainError, ChainStats, ChainSuffixIndex};
pub use csr::{AdmittedScope, CsrEdge, CsrGraph, GraphBuildError, RelationComposition};
pub use distance::{LcaIndex, SparseIncidence, WeightedDistanceError};
pub use fixture::{EdgeRecord, FixtureError, MappedFixture};
pub use forest::{ForestError, ForestPolicy, RootedForest};
pub use intervals::{IntervalError, IntervalIndex, IntervalRun};
pub use residual::{ResidualError, ResidualIndex, ResidualKind, ResidualStats};
pub use resource::{
    admit_bytes, checked_bytes, try_vec_filled, ResourceError, MAX_CANDIDATE_BYTES,
    MAX_FIXTURE_BYTES, MAX_GRAPH_BYTES,
};

macro_rules! impl_debug_error {
    ($($ty:ty),+ $(,)?) => {$(
        impl std::fmt::Display for $ty { fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result { write!(f, "{self:?}") } }
        impl std::error::Error for $ty {}
    )+};
}
impl_debug_error!(
    GraphBuildError,
    ForestError,
    WeightedDistanceError,
    FixtureError,
    IntervalError,
    ChainError,
    ResidualError,
    ResourceError
);
