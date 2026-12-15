//! Transparent reference algorithms. These favor explicit checks over speed.

mod graph;
mod numeric;
mod tree;

pub use graph::{
    boolean_transitive_closure, exact_reachability, strongly_connected_components,
    GraphCompleteness, GraphError, GraphSnapshot, ReachabilityObservation, ReachabilitySemantics,
    ReachabilityValue, TraversalDirection,
};
pub use numeric::{
    exact_dyadic_dot, exhaustive_scores, CandidateVector, ExactDyadic, NumericError,
    ScoredCandidate, MAX_EXACT_DOT_DIMENSIONS,
};
pub use tree::{RootedForest, TreeEdge, TreeError};
