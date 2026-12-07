//! BC1-03 numerical successor: one stdio MCP gateway with two authorities.
//!
//! The inherited BC1-03 server keeps its eight tools and its own store. The
//! numerical server, taken unchanged from the II-02D `memory-ascent-first-breath`
//! module, keeps its six vector tools and its own organ store. The sibling
//! `first-breath-mcp` binary is not modified and remains a separate process.

pub mod composite;
pub mod job;

pub use composite::{CompositeServer, SUCCESSOR_SERVER_NAME, SUCCESSOR_SERVER_VERSION, serve};
pub use job::{JOB_MEMORY_LIMIT_BYTES, JobError, JobGuard, JobReceipt, enforce_memory_ceiling};
