use serde::{Deserialize, Serialize};

use crate::anatomy::LifetimeClass;
use crate::telemetry::MachineAtlas;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub enum ResidencyTier {
    GpuRegistersOrShared,
    GpuVramResident,
    GpuVramCoalescedRepacked,
    CpuL3CacheEligible,
    CpuPinnedHostRam,
    NvmeFileStore,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub enum MutationRule {
    Immutable,
    AppendOnlyPrefix,
    TransactionalStagedCommit,
    EphemeralScratch,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PhysicalObject {
    pub logical_id: String,
    pub shape: Vec<usize>,
    pub numerical_repr: String,
    pub byte_len: usize,
    pub authoritative_storage: ResidencyTier,
    pub materialization: ResidencyTier,
    pub producer: String,
    pub consumers: Vec<String>,
    pub mutation_rule: MutationRule,
    pub lifetime: LifetimeClass,
    pub migration_cost_us: f64,
    pub fidelity_contract: String,
    pub speculative_epoch_scoped: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SufficiencyBoundary {
    pub operation: String,
    pub upstream_territory: ResidencyTier,
    pub downstream_territory: ResidencyTier,
    pub interface_payload: String,
    pub transferred_bytes_per_step: usize,
    pub naive_bytes_avoided: usize,
    pub composition_op: String,
    pub error_bound: String,
    pub invalid_when: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PhysicalOp {
    pub op_id: String,
    pub kind: String,
    pub territory: String,
    pub kernel_strategy: String,
    pub inputs: Vec<String>,
    pub outputs: Vec<String>,
    pub fused_with: Vec<String>,
    pub estimated_cost_ms: f64,
    pub temp_alloc_bytes: usize,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub enum LifecyclePolicy {
    AllGpuResidentAr,
    AllGpuResidentMtp,
    GpuQ4CalibratedWithHostEmb,
    GpuSuffixPlusCpuL3Prefix,
    GpuSuffixPlusPcieVmmTiered,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct HardwareTarget {
    pub gpu_name: String,
    pub sm_arch: String,
    pub free_vram_bytes: usize,
    pub cpu_l3_usable_bytes: usize,
    pub host_ram_budget_bytes: usize,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct WorkloadProfile {
    pub context_tokens: usize,
    pub query_batch_tokens: usize,
    pub expected_mtp_accept_len: f64,
    pub kv_format: String,
    pub prioritize_ttft: bool,
    pub session_switch_expected: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ExecutionPlan {
    pub plan_id: String,
    pub policy: LifecyclePolicy,
    pub use_cuda_graphs: bool,
    pub host_pin_token_embd: bool,
    pub fuse_hadamard_butterfly: bool,
    pub repack_ptq1_coalesced: bool,
    pub fused_lm_head_topk: bool,
    pub delta_net_staged_commit: bool,
    pub gpu_kv_cells: usize,
    pub cpu_prefix_kv_cells: usize,
    pub pcie_vmm_cells: usize,
    pub predicted_step_ms: f64,
    pub predicted_committed_tok_s: f64,
    pub predicted_vram_bytes: usize,
    pub predicted_host_bytes: usize,
    pub objects: Vec<PhysicalObject>,
    pub boundaries: Vec<SufficiencyBoundary>,
    pub ops: Vec<PhysicalOp>,
}

/// Expedition D/E Plan Synthesizer:
/// Derives a physical execution plan directly from (1) model memory anatomy,
/// (2) empirically measured MachineAtlas costs, and (3) workload residency trajectory.
pub fn synthesize_execution_plan(
    atlas: &MachineAtlas,
    hw: &HardwareTarget,
    wl: &WorkloadProfile,
) -> ExecutionPlan {
    const TRUNK_BYTES: usize = 5_441_600_000;
    const EMB_BYTES: usize = 278_118_400;
    const LM_HEAD_BYTES: usize = 278_118_400;
    const DELTANET_STATE_BYTES: usize = 156_631_040;
    const MTP_BYTES: usize = 239_600_000;
    const CUDA_WORKSPACE_BYTES: usize = 700 * 1024 * 1024;

    let kv_bpt = if wl.kv_format.eq_ignore_ascii_case("fp16") {
        65_536usize
    } else {
        18_432usize
    };
    let total_kv_bytes = wl.context_tokens * kv_bpt;
    let use_mtp = wl.expected_mtp_accept_len >= 1.8 && wl.query_batch_tokens >= 2;
    let active_mtp_bytes = if use_mtp { MTP_BYTES } else { 0 };

    // Decide whether keeping token_embd (265 MiB) on pinned host frees enough VRAM to avoid spillover
    let base_vram_with_emb =
        TRUNK_BYTES + EMB_BYTES + LM_HEAD_BYTES + DELTANET_STATE_BYTES + active_mtp_bytes + CUDA_WORKSPACE_BYTES;
    let base_vram_no_emb = base_vram_with_emb - EMB_BYTES;

    let fits_all_with_emb = base_vram_with_emb + total_kv_bytes <= hw.free_vram_bytes;
    let host_pin_token_embd = !fits_all_with_emb;
    let base_vram = if host_pin_token_embd {
        base_vram_no_emb
    } else {
        base_vram_with_emb
    };
    let kv_vram_budget = hw.free_vram_bytes.saturating_sub(base_vram);
    let max_kv_vram_cells = kv_vram_budget / kv_bpt.max(1);

    let (policy, gpu_kv_cells, cpu_prefix_kv_cells, pcie_vmm_cells) = if wl.context_tokens <= max_kv_vram_cells {
        let p = if use_mtp {
            if wl.kv_format.eq_ignore_ascii_case("q4_0") {
                LifecyclePolicy::GpuQ4CalibratedWithHostEmb
            } else {
                LifecyclePolicy::AllGpuResidentMtp
            }
        } else {
            LifecyclePolicy::AllGpuResidentAr
        };
        (p, wl.context_tokens, 0usize, 0usize)
    } else {
        let overflow_cells = wl.context_tokens - max_kv_vram_cells;
        let overflow_bytes = overflow_cells * kv_bpt;
        if overflow_bytes <= hw.cpu_l3_usable_bytes {
            (
                LifecyclePolicy::GpuSuffixPlusCpuL3Prefix,
                max_kv_vram_cells,
                overflow_cells,
                0usize,
            )
        } else {
            // Above L3 ceiling on DDR4 (23.7 GB/s <= 25.97 GB/s PCIe Gen4): select CUDA VMM PCIe tiering
            let pinned_suffix = max_kv_vram_cells.clamp(4096, 8192);
            let spill = wl.context_tokens.saturating_sub(pinned_suffix);
            (
                LifecyclePolicy::GpuSuffixPlusPcieVmmTiered,
                pinned_suffix,
                0usize,
                spill,
            )
        }
    };

    // Estimate step latency from measured MachineAtlas parameters
    let gpu_base_step_ms = atlas.gpu_base_step_ms.max(8.5);
    let mtp_factor = if use_mtp { 1.18 } else { 1.0 };
    let kv_vram_ms = ((gpu_kv_cells * kv_bpt) as f64) / (atlas.gpu_vram_bw_gb_s.max(500.0) * 1e6);
    let pcie_spill_ms = ((pcie_vmm_cells * kv_bpt) as f64) / (atlas.pcie_h2d_bw_gb_s.max(20.0) * 1e6);
    let cpu_l3_ms = if cpu_prefix_kv_cells > 0 {
        ((cpu_prefix_kv_cells * kv_bpt) as f64) / (atlas.cpu_l3_bw_gb_s.max(60.0) * 1e6) + 0.15
    } else {
        0.0
    };
    let fused_hadamard_gain_ms = if atlas.fused_fwht_savings_ms > 0.0 {
        atlas.fused_fwht_savings_ms
    } else {
        1.2
    };

    let predicted_step_ms = (gpu_base_step_ms * mtp_factor + kv_vram_ms + pcie_spill_ms.max(cpu_l3_ms) - fused_hadamard_gain_ms).max(4.0);
    let eff_committed = if use_mtp { wl.expected_mtp_accept_len.max(1.0) } else { 1.0 };
    let predicted_committed_tok_s = (eff_committed * 1000.0) / predicted_step_ms;

    let predicted_vram_bytes = base_vram + gpu_kv_cells * kv_bpt;
    let predicted_host_bytes = (if host_pin_token_embd { EMB_BYTES } else { 0 })
        + (cpu_prefix_kv_cells + pcie_vmm_cells) * kv_bpt;

    let boundaries = vec![
        SufficiencyBoundary {
            operation: "token_embd.lookup".into(),
            upstream_territory: if host_pin_token_embd { ResidencyTier::CpuPinnedHostRam } else { ResidencyTier::GpuVramResident },
            downstream_territory: ResidencyTier::GpuVramResident,
            interface_payload: "1..4 sparse 128-blk PTQ1_0 rows (or decoded F32)".into(),
            transferred_bytes_per_step: wl.query_batch_tokens * 5120 * 2,
            naive_bytes_avoided: EMB_BYTES,
            composition_op: "Zero-overhead H2D DMA row inject".into(),
            error_bound: "0.0 (bit-exact)".into(),
            invalid_when: "Prefill batch > 2048 unique tokens with ample VRAM".into(),
        },
        SufficiencyBoundary {
            operation: "full_attn.online_softmax_prefix".into(),
            upstream_territory: if cpu_prefix_kv_cells > 0 { ResidencyTier::CpuL3CacheEligible } else { ResidencyTier::GpuVramResident },
            downstream_territory: ResidencyTier::GpuVramResident,
            interface_payload: "Per-head (m_max, l_sum, unnormalized O_num) across 16 layers".into(),
            transferred_bytes_per_step: 16 * wl.query_batch_tokens * 24 * (256 + 2) * 4,
            naive_bytes_avoided: (cpu_prefix_kv_cells + pcie_vmm_cells) * kv_bpt,
            composition_op: "Exact log-sum-exp online softmax merge".into(),
            error_bound: "< 1e-4 L2 vs monolithic GPU attention".into(),
            invalid_when: "cpu_prefix_kv_cells spills L3 cache onto DDR4 where PCIe VMM is faster".into(),
        },
        SufficiencyBoundary {
            operation: "lm_head.topk_reduction".into(),
            upstream_territory: ResidencyTier::GpuVramCoalescedRepacked,
            downstream_territory: ResidencyTier::CpuPinnedHostRam,
            interface_payload: "Argmax / top-k candidate pairs (id, logit)".into(),
            transferred_bytes_per_step: wl.query_batch_tokens * 32 * 8,
            naive_bytes_avoided: wl.query_batch_tokens * 248_320 * 4,
            composition_op: "Distributed warp/block top-k merge".into(),
            error_bound: "0.0 exact argmax / top-k match".into(),
            invalid_when: "Full vocabulary temperature distribution required on host".into(),
        },
    ];

    let objects = vec![
        PhysicalObject {
            logical_id: "weights.trunk.ptq1_0".into(),
            shape: vec![400],
            numerical_repr: "PTQ1_0_COALESCED".into(),
            byte_len: TRUNK_BYTES,
            authoritative_storage: ResidencyTier::NvmeFileStore,
            materialization: ResidencyTier::GpuVramCoalescedRepacked,
            producer: "gguf.mmap.repack".into(),
            consumers: vec!["sm86.gemv_ptq".into()],
            mutation_rule: MutationRule::Immutable,
            lifetime: LifetimeClass::ModelImmutable,
            migration_cost_us: 0.0,
            fidelity_contract: "Exact bit-identical ternary weights + f16 scale".into(),
            speculative_epoch_scoped: false,
        },
        PhysicalObject {
            logical_id: "state.deltanet.committed".into(),
            shape: vec![48, 48, 128, 128],
            numerical_repr: "F32".into(),
            byte_len: DELTANET_STATE_BYTES,
            authoritative_storage: ResidencyTier::GpuVramResident,
            materialization: ResidencyTier::GpuVramResident,
            producer: "sm86.gdn_step".into(),
            consumers: vec!["sm86.gdn_step".into(), "host.slot_park".into()],
            mutation_rule: MutationRule::TransactionalStagedCommit,
            lifetime: LifetimeClass::TurnRollingInPlace,
            migration_cost_us: 5860.0,
            fidelity_contract: "Byte-exact invariance on zero-accept rejection".into(),
            speculative_epoch_scoped: true,
        },
    ];

    let ops = vec![
        PhysicalOp {
            op_id: "op.norm_fwht_q8".into(),
            kind: "FusedRmsNormExplicitSignsFwht1024".into(),
            territory: "GPU SM8.6 SharedMem".into(),
            kernel_strategy: "Register butterfly + warp shfl (zero 4 MiB matrix)".into(),
            inputs: vec!["hidden".into(), "norm_w".into(), "signs".into()],
            outputs: vec!["act_fwht".into()],
            fused_with: vec!["SignFlip".into(), "FWHT1024".into()],
            estimated_cost_ms: 0.35,
            temp_alloc_bytes: 0,
        },
        PhysicalOp {
            op_id: "op.gdn_layer_48x".into(),
            kind: "FusedConvRingAndDeltaNet".into(),
            territory: "GPU SM8.6 Persistent".into(),
            kernel_strategy: "In-place circular conv slot + staged delta update".into(),
            inputs: vec!["qkv".into(), "alpha".into(), "beta".into(), "S_committed".into()],
            outputs: vec!["gdn_out".into()],
            fused_with: vec!["ConvShift".into(), "SiLU".into(), "L2Norm".into(), "GDN".into()],
            estimated_cost_ms: 4.5,
            temp_alloc_bytes: 128 * 1024,
        },
    ];

    ExecutionPlan {
        plan_id: format!("memorphosis-{:?}-ctx{}", policy, wl.context_tokens),
        policy,
        use_cuda_graphs: true,
        host_pin_token_embd,
        fuse_hadamard_butterfly: true,
        repack_ptq1_coalesced: true,
        fused_lm_head_topk: true,
        delta_net_staged_commit: true,
        gpu_kv_cells,
        cpu_prefix_kv_cells,
        pcie_vmm_cells,
        predicted_step_ms,
        predicted_committed_tok_s,
        predicted_vram_bytes,
        predicted_host_bytes,
        objects,
        boundaries,
        ops,
    }
}
