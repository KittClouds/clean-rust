#![deny(unsafe_op_in_unsafe_fn)]

//! Phoenix-only adapters are isolated here so GENESIS core contracts stay portable.

mod pgg2;
mod source_map;

pub use pgg2::{
    build_csr_sidecar_new, GlobalEdgeScan, Pgg2Error, Pgg2Fixture, Pgg2OpenOptions, Pgg2Sidecar,
    ReviewAuthorityBinding, SidecarReceipt, CSR_SIDECAR_EXTENSION,
};
pub use source_map::{ContextualRegion, PhoenixSourceMap, SourceMapError};
