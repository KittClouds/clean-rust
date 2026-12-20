#![forbid(unsafe_code)]
//! GRIMOIRE GR-00 SISA-K0 kernel, v02 development implementation.
//!
//! Normative baseline: `experiments/grimoire-gr00-sisa-kernel-v01/contracts/GR00-K0-CONTRACT-V02.md`.
//! The v01 crate (`grimoire-kernel`) is kept unchanged as historical provenance.
//! This crate depends only on `sha2`. It must not depend on any other project crate.
//!
//! Module order follows the computational dependency order of the Owner direction:
//! types and signatures, registry generations, syntax and static validation, canonical
//! identities, assertion ledger and guarded admission, evaluation and queries.

pub mod algebra;
pub mod canon;
pub mod error;
pub mod eval;
pub mod fixture;
pub mod ident;
pub mod ir;
pub mod registry;
pub mod signature;
pub mod store;
pub mod syntax;
pub mod types;
pub mod validate;

pub use error::{Class, Error};
pub use registry::Registry;
pub use signature::Signature;
pub use store::Store;
pub use types::{Literal, Type};
