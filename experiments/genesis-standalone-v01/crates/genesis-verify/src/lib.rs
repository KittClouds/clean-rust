#![forbid(unsafe_code)]

//! Frozen ROB-02A compatibility and bearing assessment for supplied typed observations.
//!
//! This crate does not discover entities, extract relationships, establish entailment, or grant
//! authority. Callers separately resolve source bindings, then assess local observations, then
//! explicitly reduce those assessments across a proposition binding.

mod authority;
mod rob02a;

pub use authority::AuthorityOperand;
pub use rob02a::{
    evaluate_witness, reduce_witness_bundle, BearingState, BindingVerdict, BundleAssessment,
    DecisionReason, DomainAuthority, LocalWitnessAssessment, Modality, Polarity, PredicateId,
    QueryBinding, QueryRelationContract, QuerySlot, ResponsibilityTrace, ScopeContext,
    TypedObservation, TypedWitness, VariableId,
};
