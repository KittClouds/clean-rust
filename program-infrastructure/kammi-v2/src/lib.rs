//! Kammi V2: Research Execution Engine.
//!
//! Sits above frozen Kammi Library V1 (`kammi-ledger` / `kammi-ledger-rs`) as an
//! independent execution controller with:
//! - Executable dependency graph (`dag`, `contracts`)
//! - Durable SQLite operational state machine & fenced leases (`model`, `store`)
//! - Supervised Evaluator Host (`evaluator`)
//! - Narrow capability Authority Broker (`broker`)
//! - Bounded Agent Repair Controller (`repair`)
//! - Crash-recoverable Execution Controller (`controller`)

pub mod authority_proxy;
pub mod broker;
pub mod contracts;
pub mod controller;
pub mod dag;
pub mod evaluator;
pub mod http_library;
pub mod model;
pub mod process_evaluator;
pub mod real_evaluator;
pub mod real_v1_library;
pub mod repair;
pub mod store;
pub mod upstream_peer;
pub mod win_job;
