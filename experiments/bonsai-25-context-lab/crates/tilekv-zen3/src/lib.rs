pub mod avx2_attention;
pub mod kv_layout;
pub mod read_time_predictor;

pub use avx2_attention::{
    PartialAttentionState, TileKvThreadPool, attention_layer_avx2_tiled,
    attention_layer_avx2_with_pool, attention_layer_scalar, merge_partial_attention,
};
pub use kv_layout::{
    GQA_RATIO, HEAD_DIM, KeyMeanBias, KvFormat, N_FULL_ATTN_LAYERS, N_KV_HEADS, N_Q_HEADS,
    ParkedSessionKv, TileKvLayerStore, f16_to_f32, f32_to_f16,
};
pub use read_time_predictor::{
    AdaptiveResidencyPlan, HardwareProfile, ResidencyMode, recommend_residency,
};
