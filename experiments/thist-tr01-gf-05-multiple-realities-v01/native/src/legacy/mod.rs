//! Historical Lorentz forest, vendored byte for byte from commit
//! aeb190211a56f5e214672e559cd3f679ba56d631, rust-native/phoenix/crates/phoenix-hyperbolic/src/lorentz_tree/
//! (error, forest, geometry, model, score). Only this module file is new: it omits `index` and `mmap`.
//! It is run as a specimen. Nothing here is modified or used as a GF05 organ.
#![allow(dead_code, unused_imports)]

mod error;
mod forest;
mod geometry;
mod model;
mod score;

pub use error::{LorentzResult, LorentzTreeError};
pub use forest::LorentzForest;
pub use geometry::{hyperbolic_distance, hyperbolic_similarity01, lorentz_dot, HyperboloidPoint};
pub use model::{
    LorentzNode, LorentzQueryMode, LorentzScoreConfig, LorentzTree, LorentzTreeKind, LorentzTreeMembership,
    LorentzTreeQuery,
};
pub use score::{rank_lorentz_candidates, score_lorentz_candidate, LorentzCandidateRef, LorentzCandidateScore};
