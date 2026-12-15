use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct MachineAtlas {
    pub gpu_name: String,
    pub cpu_name: String,
    pub gpu_vram_total_bytes: usize,
    pub gpu_vram_free_bytes: usize,
    pub gpu_vram_bw_gb_s: f64,
    pub gpu_l2_bw_gb_s: f64,
    pub cpu_l3_bw_gb_s: f64,
    pub cpu_dram_bw_gb_s: f64,
    pub pcie_h2d_bw_gb_s: f64,
    pub pcie_d2h_bw_gb_s: f64,
    pub eager_64_launch_us: f64,
    pub graph_64_replay_us: f64,
    pub ptq1_native_4k_gb_s: f64,
    pub ptq1_coalesced_4k_gb_s: f64,
    pub fwht_dense_gemm_us: f64,
    pub fwht_butterfly_smem_us: f64,
    pub lm_head_materialized_ms: f64,
    pub lm_head_fused_argmax_ms: f64,
    pub gpu_base_step_ms: f64,
    pub fused_fwht_savings_ms: f64,
}

impl Default for MachineAtlas {
    fn default() -> Self {
        Self {
            gpu_name: "NVIDIA GeForce RTX 3080 12GB".into(),
            cpu_name: "AMD Ryzen 7 5800X3D".into(),
            gpu_vram_total_bytes: 12_884_377_600,
            gpu_vram_free_bytes: 11_671_699_456,
            gpu_vram_bw_gb_s: 760.0,
            gpu_l2_bw_gb_s: 1800.0,
            cpu_l3_bw_gb_s: 87.1,
            cpu_dram_bw_gb_s: 23.7,
            pcie_h2d_bw_gb_s: 25.97,
            pcie_d2h_bw_gb_s: 25.48,
            eager_64_launch_us: 0.0,
            graph_64_replay_us: 0.0,
            ptq1_native_4k_gb_s: 0.0,
            ptq1_coalesced_4k_gb_s: 0.0,
            fwht_dense_gemm_us: 0.0,
            fwht_butterfly_smem_us: 0.0,
            lm_head_materialized_ms: 0.0,
            lm_head_fused_argmax_ms: 0.0,
            gpu_base_step_ms: 11.5,
            fused_fwht_savings_ms: 1.2,
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RawMeasurement {
    pub suite: String,
    pub trial_idx: usize,
    pub arm: String,
    pub metric: String,
    pub value: f64,
    pub unit: String,
    pub p50: Option<f64>,
    pub p95: Option<f64>,
    pub host_cpu_pct: Option<f64>,
    pub gpu_vram_used_mib: Option<u64>,
    pub notes: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ParityReceipt {
    pub check_name: String,
    pub passed: bool,
    pub max_abs_diff: f64,
    pub l2_rel_error: f64,
    pub details: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PredictionEntry {
    pub workload_id: String,
    pub context_tokens: usize,
    pub kv_format: String,
    pub predicted_policy: String,
    pub predicted_tok_s: f64,
    pub observed_tok_s: f64,
    pub rel_error_pct: f64,
    pub oracle_best_tok_s: f64,
    pub regret_pct: f64,
}
