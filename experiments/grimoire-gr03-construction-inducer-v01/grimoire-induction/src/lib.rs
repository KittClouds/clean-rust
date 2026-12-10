//! GR-03 construction inducer. Contracts are the `GR03-*.md` documents in the campaign directory;
//! deviations from them are listed in `GR03-AMENDMENT-01-PRE-FREEZE.md`.
//!
//! `surface`, `grammar` and `learner` are the inducer. They read demonstrations, read-only evidence
//! stores, a K0 registry snapshot and the unmodified GR-01 transducer. They hold no mutable store,
//! no `TrustedHarness` and no publication authority, and their entry points accept no gold.
//! `publish` is the harness side. `oracle` and `checker` build and score the experiment.
#![forbid(unsafe_code)]

pub mod checker;
pub mod grammar;
pub mod learner;
pub mod oracle;
pub mod publish;
pub mod rng;
pub mod runner;
pub mod surface;
