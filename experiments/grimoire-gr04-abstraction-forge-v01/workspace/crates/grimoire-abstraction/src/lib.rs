#![forbid(unsafe_code)]
//! GR-04 Abstraction Forge learner (design A0, amendment A1).
//!
//! The learner reads programs, a registry and an evidence store. It never writes evidence: it has no
//! use of the kernel's admission capability.

pub mod antiunify;
pub mod candidates;
pub mod code;
pub mod def;
pub mod equiv;
pub mod node;
pub mod rewrite;
pub mod search;
pub mod select;
pub mod universe;
