//! GRIMOIRE GR-02 correspondence learner (experimental scope).
//!
//! `learner` acquires a lexical correspondence from passive observations and publishes it. `checker`
//! is the independent identifiability oracle and never calls the transducer. `oracle` builds the
//! registry, worlds and trials, and is the only module that knows the true meanings. `baselines`
//! holds the comparison learners of the experimental contract.
#![forbid(unsafe_code)]

pub mod baselines;
pub mod checker;
pub mod learner;
pub mod oracle;
pub mod rng;
