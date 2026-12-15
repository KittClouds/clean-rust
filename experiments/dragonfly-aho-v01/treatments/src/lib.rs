//! DA-03 treatment and benchmark workspace for Dragonfly I.
//!
//! - [`packed`]: R1 (breadth-first packed CSR) and R2 (R1 plus a fully resolved dense prefix).
//! - [`workload`]: deterministic, labelled-synthetic inventories and workload texts.
//!
//! The production kernel does not depend on this crate. Daachorse appears here as a reference
//! only, through the oracle and the benchmark binary.

pub mod packed;
pub mod workload;
