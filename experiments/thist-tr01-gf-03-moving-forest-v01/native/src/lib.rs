//! Greenfield III, The Moving Forest: oriented hyperbolic isometries (FrameIsometry), a symbolic word compiler
//! and relative observers, a fixed-axis light-cone observer, score observations, active relocation, passive
//! gauge changes, transactional mutation, and boundary invalidation.
//! Predecessor (GF02) algorithms are transcribed in `gf02` and cross-checked against the registered GF02 values.
//! Interval arithmetic is not implemented in this crate; the outward-rounded intervals are in the Python harness.

pub mod compile;
pub mod contract;
pub mod forest;
pub mod frame;
pub mod gf02;
pub mod lightcone;
pub mod observe;
pub mod rapidity;
pub mod tree;
