pub mod b3_intelligence;
pub mod binary_persist;
pub mod corpus;
pub mod embed_lifecycle;
pub mod eval_metrics;
pub mod generation;
pub mod live_refresh;
pub mod p3_convergence;
pub mod p4_readiness;
pub mod policy;
pub mod retrieval;
pub mod service;

pub fn link_smoke_check() {
    let _ = std::any::type_name::<phoenix_lexical_qps::QpsBuilder>();
    let _ = std::any::type_name::<phoenix_wild_02::proof_graph::TypedGraphIndex>();
    let _ = std::any::type_name::<kammi_embed::PhoenixEmbedder>();
    let _ = std::any::type_name::<phoenix_memory_embeddings::VerifiedEmbeddingPagesV1>();
    let _ = std::any::type_name::<phoenix_turboquant::VerifiedQuantizedIndex>();
    let _ = std::any::type_name::<kammi_link_library::LabLibrary>();
}

#[cfg(test)]
mod tests;
