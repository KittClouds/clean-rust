use serde::{Deserialize, Serialize};

use crate::gguf::{GgmlType, GgufFile};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ModelArchitecture {
    pub name: String,
    pub n_layers: usize,
    pub n_deltanet_layers: usize,
    pub n_full_attn_layers: usize,
    pub has_mtp_layer: bool,
    pub hidden_size: usize,
    pub ffn_size: usize,
    pub vocab_size: usize,
    pub q_heads: usize,
    pub kv_heads: usize,
    pub head_dim: usize,
    pub gdn_k_heads: usize,
    pub gdn_v_heads: usize,
    pub gdn_head_dim: usize,
    pub gdn_conv_kernel: usize,
    pub max_context: usize,
    pub hadamard_block_size: usize,
    pub total_gguf_bytes: usize,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub enum LifetimeClass {
    ModelImmutable,
    TurnRollingInPlace,
    ContextAppendImmutablePrefix,
    LayerTransientActivation,
    SpeculativeDraftTransient,
    SessionCheckpointPersistent,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub enum ExecutionPhase {
    ModelInit,
    PromptPrefill,
    AutoregressiveDecode,
    MtpDraftAndVerify,
    SpeculativeRejection,
    ContextGrowth,
    SessionSuspension,
    SessionRestoration,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ObjectClassRecord {
    pub class_id: String,
    pub description: String,
    pub representation: String,
    pub total_bytes_formula: String,
    pub measured_bytes: usize,
    pub count: usize,
    pub producers: Vec<String>,
    pub consumers: Vec<String>,
    pub mutation_rule: String,
    pub lifetime: LifetimeClass,
    pub reuse_distance: String,
    pub materialization_note: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct MemoryAtlasSummary {
    pub architecture: ModelArchitecture,
    pub objects: Vec<ObjectClassRecord>,
    pub ggml_type_byte_totals: Vec<(String, usize, usize)>,
    pub hadamard_runtime_tax: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ResidencyTrajectoryEntry {
    pub object_class: String,
    pub phase: ExecutionPhase,
    pub default_residency: String,
    pub memorphosis_residency: String,
    pub movement_or_elimination: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ResidencyTrajectoriesReport {
    pub model_name: String,
    pub entries: Vec<ResidencyTrajectoryEntry>,
}

pub fn build_bonsai_memory_anatomy(gguf: &GgufFile) -> MemoryAtlasSummary {
    let arch = ModelArchitecture {
        name: gguf
            .kv
            .get("general.name")
            .and_then(|v| v.as_str())
            .unwrap_or("Ternary-Bonsai-2.5-27B")
            .to_owned(),
        n_layers: 64,
        n_deltanet_layers: 48,
        n_full_attn_layers: 16,
        has_mtp_layer: gguf.tensor("blk.64.nextn.eh_proj.weight").is_ok(),
        hidden_size: 5120,
        ffn_size: 17408,
        vocab_size: 248_320,
        q_heads: 24,
        kv_heads: 4,
        head_dim: 256,
        gdn_k_heads: 16,
        gdn_v_heads: 48,
        gdn_head_dim: 128,
        gdn_conv_kernel: 4,
        max_context: 262_144,
        hadamard_block_size: gguf.hadamard.block_size,
        total_gguf_bytes: gguf.file_len(),
    };

    let mut trunk_ptq_bytes = 0usize;
    let mut trunk_ptq_cnt = 0usize;
    let mut f32_norm_ssm_bytes = 0usize;
    let mut f32_cnt = 0usize;
    let mut mtp_bytes = 0usize;
    let mut mtp_cnt = 0usize;
    let mut tok_embd_bytes = 0usize;
    let mut lm_head_bytes = 0usize;

    for t in &gguf.tensors {
        if t.name == "token_embd.weight" {
            tok_embd_bytes = t.byte_len;
        } else if t.name == "output.weight" {
            lm_head_bytes = t.byte_len;
        } else if t.name.starts_with("blk.64.") {
            mtp_bytes += t.byte_len;
            mtp_cnt += 1;
        } else if t.ggml_type == GgmlType::Ptq1_0 {
            trunk_ptq_bytes += t.byte_len;
            trunk_ptq_cnt += 1;
        } else if t.ggml_type == GgmlType::F32 {
            f32_norm_ssm_bytes += t.byte_len;
            f32_cnt += 1;
        }
    }

    let objects = vec![
        ObjectClassRecord {
            class_id: "weights.trunk.ptq1_0".into(),
            description: "400 base transformer PTQ1_0 ternary matrices (64 layers: attn + ffn_gate/up/down)".into(),
            representation: "PTQ1_0 (1.75 bpw, 28 B / 128 trits, Hadamard-folded)".into(),
            total_bytes_formula: "sum(400 PTQ1_0 trunk tensors)".into(),
            measured_bytes: trunk_ptq_bytes,
            count: trunk_ptq_cnt,
            producers: vec!["GGUF mmap at init".into()],
            consumers: vec!["Per-layer projection kernels (1x read per step)".into()],
            mutation_rule: "Strictly immutable".into(),
            lifetime: LifetimeClass::ModelImmutable,
            reuse_distance: "1 token step (~5.5 GB intervening weight stream -> zero L2 cache reuse across steps)".into(),
            materialization_note: "Eligible for coalesced warp-native repacking (`Ptq1BitSliced`) instead of 28-byte strided reads".into(),
        },
        ObjectClassRecord {
            class_id: "weights.vocab.token_embd".into(),
            description: "Token embedding table (248,320 x 5,120) inverse-Hadamard latent rows".into(),
            representation: "PTQ1_0 (1.75 bpw)".into(),
            total_bytes_formula: "248320 * (5120 / 128) * 28 B".into(),
            measured_bytes: tok_embd_bytes,
            count: 1,
            producers: vec!["GGUF mmap at init".into()],
            consumers: vec!["Token lookup GET_ROWS (1..4 rows = 1,120..4,480 B read per step)".into()],
            mutation_rule: "Strictly immutable".into(),
            lifetime: LifetimeClass::ModelImmutable,
            reuse_distance: "Sparse single-row access; pinning all 265 MiB in VRAM wastes ~15,090 Q4_0 KV cells".into(),
            materialization_note: "Prime candidate for host-pinned CPU lookup + 20 KB H2D transfer (<35 us)".into(),
        },
        ObjectClassRecord {
            class_id: "weights.vocab.lm_head".into(),
            description: "Untied output projection matrix (248,320 x 5,120 PTQ1_0, Hadamard-folded)".into(),
            representation: "PTQ1_0 (1.75 bpw)".into(),
            total_bytes_formula: "248320 * (5120 / 128) * 28 B".into(),
            measured_bytes: lm_head_bytes,
            count: 1,
            producers: vec!["GGUF mmap at init".into()],
            consumers: vec!["Final logits projection + greedy/top-k sampling".into()],
            mutation_rule: "Strictly immutable".into(),
            lifetime: LifetimeClass::ModelImmutable,
            reuse_distance: "Once per forward step (MTP K=3 amortizes across 4 candidate rows)".into(),
            materialization_note: "Fused block argmax/top-k avoids materializing 993 KB per token logit vector".into(),
        },
        ObjectClassRecord {
            class_id: "weights.trunk.f32_norms_and_ssm".into(),
            description: "RMSNorm weights, QK-norm weights, ssm_a, ssm_dt.bias, ssm_alpha/beta, ssm_conv1d, ssm_norm".into(),
            representation: "F32".into(),
            total_bytes_formula: "sum(trunk F32 small tensors)".into(),
            measured_bytes: f32_norm_ssm_bytes,
            count: f32_cnt,
            producers: vec!["GGUF mmap at init".into()],
            consumers: vec!["Per-layer norm / DeltaNet control gates".into()],
            mutation_rule: "Strictly immutable".into(),
            lifetime: LifetimeClass::ModelImmutable,
            reuse_distance: "Read once per layer per step (~100 MiB total across 64 layers)".into(),
            materialization_note: "Keep resident in VRAM; fuse norms + Hadamard signs into adjacent kernels".into(),
        },
        ObjectClassRecord {
            class_id: "weights.mtp.blk64_q4_0".into(),
            description: "Optional Multi-Token Prediction layer blk.64 (8 Q4_0 projections + F32 norms/nextn)".into(),
            representation: "Q4_0 + F32".into(),
            total_bytes_formula: "sum(blk.64.*)".into(),
            measured_bytes: mtp_bytes,
            count: mtp_cnt,
            producers: vec!["GGUF mmap (optional unless MTP active)".into()],
            consumers: vec!["Draft proposal K=1..3 step".into()],
            mutation_rule: "Immutable".into(),
            lifetime: LifetimeClass::ModelImmutable,
            reuse_distance: "Only active when MTP enabled".into(),
            materialization_note: "Can be freed (~228 MiB saved) in pure-AR tight-VRAM configurations".into(),
        },
        ObjectClassRecord {
            class_id: "state.deltanet.recurrent_s".into(),
            description: "48 Gated DeltaNet recurrent state matrices (48 heads x 128 x 128 F32 per layer)".into(),
            representation: "F32 (or BF16/FP16 scratch)".into(),
            total_bytes_formula: "48 * 48 * 128 * 128 * 4 B".into(),
            measured_bytes: 48 * 48 * 128 * 128 * 4,
            count: 48,
            producers: vec!["DeltaNet transition per layer".into()],
            consumers: vec!["Next token DeltaNet transition + session checkpoint".into()],
            mutation_rule: "In-place authoritative commit ONLY upon verification; transactional scratch during MTP verify".into(),
            lifetime: LifetimeClass::TurnRollingInPlace,
            reuse_distance: "1 step (3 MiB/layer -> easily persists across layers in VRAM)".into(),
            materialization_note: "DO NOT clone 144 MiB x 4 for MTP rollback; keep S_committed immutable until accept count known".into(),
        },
        ObjectClassRecord {
            class_id: "state.deltanet.conv1d".into(),
            description: "48 causal conv1d rolling buffers (3 x 10,240 F32 per layer)".into(),
            representation: "F32".into(),
            total_bytes_formula: "48 * 3 * 10240 * 4 B".into(),
            measured_bytes: 48 * 3 * 10240 * 4,
            count: 48,
            producers: vec!["DeltaNet qkv_mixed shift".into()],
            consumers: vec!["Next step SSM_CONV".into()],
            mutation_rule: "Transactional 3-slot ring; revert pointer on speculative reject".into(),
            lifetime: LifetimeClass::TurnRollingInPlace,
            reuse_distance: "1 step (120 KiB/layer; ggml runs 5 view/concat/copy nodes per layer -> fuse into 1 circular slot)".into(),
            materialization_note: "Eliminates 48 x 5 = 240 unnecessary kernel nodes per token".into(),
        },
        ObjectClassRecord {
            class_id: "state.full_attn.kv_cache".into(),
            description: "16 full-attention layers KV cache (4 KV heads x 256 dim)".into(),
            representation: "FP16 (65,536 B/tok) or Q4_0 + mean-center bias (18,432 B/tok)".into(),
            total_bytes_formula: "ctx_tokens * 16 * 2 * 4 * (bytes per 256-vec)".into(),
            measured_bytes: 18_432 * 32_768,
            count: 16,
            producers: vec!["Full attention layers 3,7,...,63".into()],
            consumers: vec!["FlashAttention suffix (GPU) / TileKV-L3 or VMM PCIe prefix".into()],
            mutation_rule: "Append-only immutable prefix; uncommitted MTP suffix truncated on reject".into(),
            lifetime: LifetimeClass::ContextAppendImmutablePrefix,
            reuse_distance: "Re-read linearly every step across all 16 full-attn layers".into(),
            materialization_note: "Prefix (t < ctx - suffix) is immutable -> zero-copy CPU L3 / VMM PCIe eligible".into(),
        },
        ObjectClassRecord {
            class_id: "scratch.prism_hadamard.1024".into(),
            description: "PrismML runtime dense FP32 1024x1024 Walsh-Hadamard matrix + explicit sign buffers".into(),
            representation: "F32 dense matrix (4 MiB) + signs".into(),
            total_bytes_formula: "1024 * 1024 * 4 B + sum(sign_widths) * 4 B".into(),
            measured_bytes: 1024 * 1024 * 4 + 28_672 * 4,
            count: 4,
            producers: vec!["Synthesized on init from prism.hadamard metadata".into()],
            consumers: vec!["402 Hadamard transforms/step in ggml via dense MUL_MAT".into()],
            mutation_rule: "Immutable scratch".into(),
            lifetime: LifetimeClass::ModelImmutable,
            reuse_distance: "Used 402x/token in stock runtime; ELIMINATED by on-the-fly shared-memory FWHT-1024 butterfly".into(),
            materialization_note: "Key MEMORPHOSIS finding: stock llama.cpp performs 402x 1024x1024 dense GEMMs instead of fused in-register butterfly".into(),
        },
        ObjectClassRecord {
            class_id: "scratch.activations.step".into(),
            description: "Peak transient step buffers (residual 5120, ffn_gate/up 17408, Qcur_full 12288, logits 248320)".into(),
            representation: "F32 / FP16 / Q8_1".into(),
            total_bytes_formula: "batch_tokens * (5120*4 + 17408*4*2 + 248320*4)".into(),
            measured_bytes: 4 * (5120 * 4 + 17408 * 8 + 248_320 * 4),
            count: 1,
            producers: vec!["Single ping-pong arena".into()],
            consumers: vec!["Immediate next operator (dead after layer)".into()],
            mutation_rule: "Overwritten every layer (zero persistence)".into(),
            lifetime: LifetimeClass::LayerTransientActivation,
            reuse_distance: "Immediate (L1/L2/shared memory if fused)".into(),
            materialization_note: "Stock llama.cpp writes ~250 intermediate activation tensors/layer across global VRAM".into(),
        },
    ];

    MemoryAtlasSummary {
        architecture: arch,
        objects,
        ggml_type_byte_totals: vec![
            ("Ptq1_0_trunk".into(), trunk_ptq_cnt, trunk_ptq_bytes),
            ("Ptq1_0_vocab_embd".into(), 1, tok_embd_bytes),
            ("Ptq1_0_lm_head".into(), 1, lm_head_bytes),
            ("F32_norms_and_ssm".into(), f32_cnt, f32_norm_ssm_bytes),
            ("Q4_0_and_F32_mtp_blk64".into(), mtp_cnt, mtp_bytes),
        ],
        hadamard_runtime_tax: "Verified in ref_eval_callback.txt: PrismML dispatches 4,309 ggml nodes per forward step including MUL_MAT(prism.hadamard.1024) dense 1024x1024 FP32 GEMMs before folded ternary weights and ssm_out PERMUTE+CONT.".into(),
    }
}

pub fn build_residency_trajectories(arch: &ModelArchitecture) -> ResidencyTrajectoriesReport {
    use ExecutionPhase::*;
    let entries = vec![
        ResidencyTrajectoryEntry {
            object_class: "weights.vocab.token_embd (265.2 MiB)".into(),
            phase: ModelInit,
            default_residency: "VRAM (265.2 MiB static allocation)".into(),
            memorphosis_residency: "Host Pinned RAM / Zero-Copy mmap (0 MiB VRAM)".into(),
            movement_or_elimination: "Frees 265.2 MiB VRAM (+15,090 Q4_0 KV cells); lookup ships 1-4 rows (1.1-4.5 KiB) H2D in ~35 us".into(),
        },
        ResidencyTrajectoryEntry {
            object_class: "weights.mtp.blk64 (228.5 MiB)".into(),
            phase: AutoregressiveDecode,
            default_residency: "Skipped if draft_max=0 at boot; otherwise pinned in VRAM".into(),
            memorphosis_residency: "VRAM under MTP active; Unloaded / Host-parked when draft_rate < crossover".into(),
            movement_or_elimination: "Dynamic residency lease frees 228.5 MiB on low-acceptance or memory-pressure regimes".into(),
        },
        ResidencyTrajectoryEntry {
            object_class: "scratch.prism_hadamard.1024 (4.0 MiB + 402 GEMMs/tok)".into(),
            phase: AutoregressiveDecode,
            default_residency: "Materialized F32 1024x1024 matrix in VRAM; dense MUL_MAT per layer".into(),
            memorphosis_residency: "Eliminated (fused in-register/shared-memory FWHT-1024 butterfly inside Norm/SwiGLU)".into(),
            movement_or_elimination: "Zero global matrix reads; replaces 1024^2 FLOPs with 10*1024 butterfly ops + fuses kernel launches".into(),
        },
        ResidencyTrajectoryEntry {
            object_class: "state.deltanet.recurrent_s (144 MiB)".into(),
            phase: MtpDraftAndVerify,
            default_residency: "Full copy/update in VRAM".into(),
            memorphosis_residency: "Immutable S_committed in VRAM + lightweight step deltas / 1-slot staged commit".into(),
            movement_or_elimination: "Prevents 4x144 MiB = 576 MiB checkpoint duplication during speculative branching".into(),
        },
        ResidencyTrajectoryEntry {
            object_class: "state.deltanet.recurrent_s (144 MiB)".into(),
            phase: SpeculativeRejection,
            default_residency: "Overwrite/restore checkpoint".into(),
            memorphosis_residency: "Discard uncommitted trajectory buffer (O(1) pointer discard, zero state rollback copy)".into(),
            movement_or_elimination: "Guarantees byte-exact S_committed invariance under repeated partial or full rejection".into(),
        },
        ResidencyTrajectoryEntry {
            object_class: "state.full_attn.kv_cache".into(),
            phase: ContextGrowth,
            default_residency: "All-VRAM (OOMs >32K FP16 / >98K Q4_0) or fixed VMM --kv-vram-cells".into(),
            memorphosis_residency: "GpuOnly (<= VRAM cap) -> L3HotPrefixSplit (overflow <= 88 MiB) -> PcieCudaVmmTiered (>88 MiB)".into(),
            movement_or_elimination: "Physical machine-atlas driven transition prevents 23.7 GB/s DDR4 CPU regression beyond L3".into(),
        },
        ResidencyTrajectoryEntry {
            object_class: "Session State (DeltaNet S + Conv + KV)".into(),
            phase: SessionSuspension,
            default_residency: "llama-server /slots/0 serialized NVMe file (1.33 GiB in 23.95 s at 42K)".into(),
            memorphosis_residency: "Pinned Host RAM async D2H ring (~897 MiB @ 25.48 GB/s -> ~35 ms)".into(),
            movement_or_elimination: "Separates RAM-resident warm parking (~35 ms) from durable NVMe checkpointing (~24 s)".into(),
        },
        ResidencyTrajectoryEntry {
            object_class: "Session State (DeltaNet S + Conv + KV)".into(),
            phase: SessionRestoration,
            default_residency: "File restore (2.33 s from OS page cache) or re-prefill (39.53 s)".into(),
            memorphosis_residency: "Pinned Host RAM H2D async restore (~35 ms) + immediate CUDA Graph resume".into(),
            movement_or_elimination: format!("Restores full {}+{} state with zero recomputation", arch.n_deltanet_layers, arch.n_full_attn_layers),
        },
    ];
    ResidencyTrajectoriesReport {
        model_name: arch.name.clone(),
        entries,
    }
}
