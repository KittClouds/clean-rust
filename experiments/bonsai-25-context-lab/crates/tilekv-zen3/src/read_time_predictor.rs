use crate::kv_layout::KvFormat;
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct HardwareProfile {
    pub gpu_free_vram_bytes: usize,
    pub model_plus_recurrent_bytes: usize,
    pub cpu_l3_budget_bytes: usize,
    pub cpu_l3_bw_gb_s: f64,
    pub cpu_dram_bw_gb_s: f64,
    pub pcie_h2d_bw_gb_s: f64,
    pub gpu_step_budget_ms: f64,
}

impl Default for HardwareProfile {
    /// Calibrated directly on Kitt's workstation (`RTX 3080 12 GB` + `Ryzen 7 5800X3D`):
    /// - Raw L3 64 MiB read ceiling: `87.1 GB/s` (usable L3 slice `88 MiB`)
    /// - Raw DDR4 288 MiB read ceiling: `23.7 GB/s` (TileKV AVX2 effective Q4_0 `~9.1 GB/s`)
    /// - Pinned PCIe Gen 4 x16 transfer ceiling: `25.97 GB/s` H2D
    fn default() -> Self {
        Self {
            gpu_free_vram_bytes: 12_288 * 1024 * 1024,
            model_plus_recurrent_bytes: 7_800_000_000, // ~5.80 GiB weights + ~2 GiB DeltaNet/runtime buffers
            cpu_l3_budget_bytes: 88 * 1024 * 1024,     // usable share of 96 MiB 5800X3D L3 V-Cache
            cpu_l3_bw_gb_s: 87.1,
            cpu_dram_bw_gb_s: 23.7,
            pcie_h2d_bw_gb_s: 25.97,
            gpu_step_budget_ms: 15.0,
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub enum ResidencyMode {
    GpuOnly,
    L3HotPrefixSplit,
    PcieCudaVmmTiered,
    ColdDdr4SplitWithMtp,
    HostParkOrDecompress,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct AdaptiveResidencyPlan {
    pub mode: ResidencyMode,
    pub gpu_suffix_tokens: usize,
    pub cpu_prefix_tokens: usize,
    pub predicted_cpu_prefix_ms: f64,
    pub fits_l3_vcache: bool,
}

/// TileKV read-time predictor + Adaptive Context Residency Controller (`B25-D1`).
/// Above the 96 MiB 3D V-Cache ceiling, when `pcie_h2d_bw_gb_s >= cpu_dram_bw_gb_s`
/// (true on dual-channel DDR4 + PCIe Gen 4 x16), PrismML CUDA VMM `--kv-vram-cells`
/// outperforms AVX2 DDR4 prefix compute.
pub fn recommend_residency(
    hw: &HardwareProfile,
    fmt: KvFormat,
    context_tokens: usize,
    mtp_verify_tokens: usize,
) -> AdaptiveResidencyPlan {
    let bpt = fmt.bytes_per_token_model();
    let vram_for_kv = hw
        .gpu_free_vram_bytes
        .saturating_sub(hw.model_plus_recurrent_bytes);
    let max_gpu_tokens = vram_for_kv / bpt.max(1);

    if context_tokens <= max_gpu_tokens {
        return AdaptiveResidencyPlan {
            mode: ResidencyMode::GpuOnly,
            gpu_suffix_tokens: context_tokens,
            cpu_prefix_tokens: 0,
            predicted_cpu_prefix_ms: 0.0,
            fits_l3_vcache: true,
        };
    }

    let overflow_tokens = context_tokens - max_gpu_tokens;
    let cpu_bytes = overflow_tokens * bpt;
    let fits_l3 = cpu_bytes <= hw.cpu_l3_budget_bytes;
    let eff_bw_gb_s = if fits_l3 {
        hw.cpu_l3_bw_gb_s
    } else if hw.pcie_h2d_bw_gb_s >= hw.cpu_dram_bw_gb_s {
        hw.pcie_h2d_bw_gb_s
    } else {
        hw.cpu_dram_bw_gb_s
    };
    let raw_sweep_ms = (cpu_bytes as f64) / (eff_bw_gb_s * 1e6);
    let per_tok_amortized_ms = raw_sweep_ms / (mtp_verify_tokens.max(1) as f64);

    let mode = if fits_l3 {
        ResidencyMode::L3HotPrefixSplit
    } else if hw.pcie_h2d_bw_gb_s >= hw.cpu_dram_bw_gb_s {
        ResidencyMode::PcieCudaVmmTiered
    } else if per_tok_amortized_ms <= hw.gpu_step_budget_ms {
        ResidencyMode::ColdDdr4SplitWithMtp
    } else {
        ResidencyMode::HostParkOrDecompress
    };

    AdaptiveResidencyPlan {
        mode,
        gpu_suffix_tokens: max_gpu_tokens,
        cpu_prefix_tokens: overflow_tokens,
        predicted_cpu_prefix_ms: raw_sweep_ms,
        fits_l3_vcache: fits_l3,
    }
}
