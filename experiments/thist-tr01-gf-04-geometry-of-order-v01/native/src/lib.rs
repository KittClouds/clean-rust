//! Greenfield IV, The Geometry of Order. Graph authority (`oracle`) is computed from parent relations only and
//! never from geometry. Geometric observers (`cone`, `cap`, `laminar`, `region`) return observation states that
//! carry no authority. `relation` and `traverse` decide what a path may mean.

pub mod cone;
pub mod invalidate;

pub mod io;
pub mod legacy;
pub mod metrics;
pub mod oracle;
pub mod place;
pub mod region;
pub mod relation;
pub mod repair;
pub mod rng;
