//! Versioned CRYSTALLIS operational runtime & C6B custody loader for ORRÆA.
//!
//! This crate preserves frozen C00 (`C5`) and C01 (`C6B`) numerical representations,
//! exposes explicitly selectable semantic execution profiles without modifying any
//! legacy/Sovereign behavior, enforces 64-hex BLAKE3 verification on quantized
//! trunk bundles, and tracks load/evict lifecycle telemetry cleanly.

use std::collections::HashSet;
use std::fs::{self, File};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::time::Instant;

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use thiserror::Error;
use tokenizers::{Tokenizer, TruncationDirection, TruncationParams, TruncationStrategy};

use crystallis_core::{
    CrystallisCoreError, F32LayerWeights, F32LinearWeight, HIDDEN_SIZE, INTERMEDIATE_SIZE,
    JinaFp16Checkpoint, NUM_LAYERS, ProjKind,
};
use crystallis_cpu::c01_kernels::{build_c01_cpu_layers, C01CpuFlavor, C01PackedLayer};
use crystallis_cpu::{CalibrationStats, CpuHostModel, CpuScratch, CpuTrunk};
use crystallis_cuda::tensor_crystal::{GpuArithMode, TensorCrystalEngine};
use crystallis_cuda::{CrystallisCudaError, GpuEmbedPlacement, GpuVramTelemetry};
use crystallis_quant::{
    DEFAULT_ROTATION_SEED, MatrixQuantStats, QuantConfig, QuantizedLinear, ScalarCodebook,
    ScaleOptMode, SignedBlockHadamard, quantize_linear_matrix,
};

pub const DEFAULT_JINA_ROOT: &str = r"D:\phoenix-models\jina-embeddings-v5-text-nano-retrieval";
pub const DEFAULT_C6B_CACHE_DIR: &str = r"D:\crystallis-c01-artifacts";
pub const DEFAULT_CALIBRATION_CORPUS_ROOT: &str = r"C:\code land\clean-rust\experiments\phoenix-hybrid-01";
pub const C6B_BUNDLE_FILENAME: &str = "c6b_frozen_v1.crbin";
pub const FROZEN_MODEL_ID: &str = "jinaai/jina-embeddings-v5-text-nano-retrieval";
pub const FROZEN_C5_BLAKE3: &str = "54e8cda7543d39dcb0d0364b9baa3ab03ecfa47983c419a65810f8bf6bec575f";
pub const FROZEN_C6B_BLAKE3: &str = "77d070b80efa3039dcf07222675f1896b3eacc5eede77fa984376f598cb75da4";

pub const MAX_SEQ_LEN: usize = 1024;
pub const DEFAULT_GPU_MICROBATCH_SEQS: usize = 24;
pub const DEFAULT_GPU_MICROBATCH_TOKENS: usize = 2048;
pub const DEFAULT_CPU_MICROBATCH_SEQS: usize = 8;
pub const DEFAULT_CPU_MICROBATCH_TOKENS: usize = 2048;

const CRBIN_MAGIC: &[u8; 8] = b"CRBINC6B";
const CRBIN_VERSION: u32 = 1;

pub type QLayer7 = (
    QuantizedLinear,
    QuantizedLinear,
    QuantizedLinear,
    QuantizedLinear,
    QuantizedLinear,
    QuantizedLinear,
    QuantizedLinear,
);

#[derive(Debug, Error)]
pub enum CrystallisRuntimeError {
    #[error("core error: {0}")]
    Core(#[from] CrystallisCoreError),
    #[error("cuda error: {0}")]
    Cuda(#[from] CrystallisCudaError),
    #[error("io error: {0}")]
    Io(#[from] std::io::Error),
    #[error("custody verification failed: {0}")]
    Custody(String),
    #[error("rejected backend candidate: {0}")]
    RejectedCandidate(String),
    #[error("invalid argument: {0}")]
    InvalidArg(String),
    #[error("serialization error: {0}")]
    Serde(String),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CrystallisProfile {
    /// G5 Tensor Crystal + HostPinnedAsyncF16: qualified compact GPU encoder.
    G5CompactHost,
    /// G3 Projection Crystal + HostPinnedAsyncF16: bulk-ingestion GPU encoder.
    G3IngestHost,
    /// G5 Tensor Crystal + DeviceResidentF16: diagnostic higher-VRAM variant.
    G5DeviceResident,
    /// P3 M=4 N=2 AVX2 int8 host CPU packed encoder.
    P3PackedCpu,
    /// P5 Projection-local FP32 host CPU bulk encoder.
    P5ProjCpu,
    /// P1 C00 int8 baseline (diagnostic predecessor preserved).
    P1C00Cpu,
    /// P2 C01 audited M=4 N=1 int8 CPU (diagnostic predecessor preserved).
    P2AuditedCpu,
    /// G1 SIMT Q4 CUDA kernel (diagnostic predecessor preserved).
    G1SimtHost,
    /// G2 Reconstruct-to-cuBLAS (diagnostic predecessor preserved).
    G2ReconCublas,
    /// P6 Pairwise activation LUT (empirically rejected in C01 due to cos ~0.002 collapse).
    P6PairActLut,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum LifecycleState {
    Cold,
    Warm,
    Evicted,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CrystallisProfileInfo {
    pub profile_id: &'static str,
    pub backend_family: &'static str,
    pub device_kind: &'static str,
    pub arith_label: &'static str,
    pub placement_label: &'static str,
    pub experimental_only: bool,
    pub rejected: bool,
    pub notes: &'static str,
}

impl CrystallisProfile {
    pub fn from_id(id: &str) -> Option<Self> {
        match id {
            "crystal-compact" | "g5-compact-host" | "g5_compact_host" => Some(Self::G5CompactHost),
            "crystal-ingest" | "g3-ingest-host" | "g3_ingest_host" => Some(Self::G3IngestHost),
            "crystal-device" | "g5-device-resident" | "g5_device_resident" => Some(Self::G5DeviceResident),
            "crystal-cpu" | "p3-packed-cpu" | "p3_packed_cpu" => Some(Self::P3PackedCpu),
            "crystal-cpu-ingest" | "p5-proj-cpu" | "p5_proj_cpu" => Some(Self::P5ProjCpu),
            "crystal-cpu-p1" | "p1-c00-cpu" => Some(Self::P1C00Cpu),
            "crystal-cpu-p2" | "p2-audited-cpu" => Some(Self::P2AuditedCpu),
            "crystal-g1" | "g1-simt-host" => Some(Self::G1SimtHost),
            "crystal-g2" | "g2-recon-cublas" => Some(Self::G2ReconCublas),
            "crystal-p6" | "p6-pair-act-lut" => Some(Self::P6PairActLut),
            _ => None,
        }
    }

    pub fn info(self) -> CrystallisProfileInfo {
        match self {
            Self::G5CompactHost => CrystallisProfileInfo {
                profile_id: "crystal-compact",
                backend_family: "crystallis_gpu_mma",
                device_kind: "cuda",
                arith_label: "g5_tensor_crystal",
                placement_label: "host_pinned_async_f16",
                experimental_only: false,
                rejected: false,
                notes: "C01 primary compact GPU host: ~33 MiB resident VRAM, FP16 embed staged async from host RAM.",
            },
            Self::G3IngestHost => CrystallisProfileInfo {
                profile_id: "crystal-ingest",
                backend_family: "crystallis_gpu_proj_local",
                device_kind: "cuda",
                arith_label: "g3_proj_local",
                placement_label: "host_pinned_async_f16",
                experimental_only: false,
                rejected: false,
                notes: "C01 GPU bulk-ingest host: decode-on-demand into projection scratch + cuBLAS FP16 GEMM.",
            },
            Self::G5DeviceResident => CrystallisProfileInfo {
                profile_id: "crystal-device",
                backend_family: "crystallis_gpu_mma",
                device_kind: "cuda",
                arith_label: "g5_tensor_crystal",
                placement_label: "device_resident_f16",
                experimental_only: true,
                rejected: false,
                notes: "Diagnostic G5 placement with ~235 MiB embedding table resident on GPU.",
            },
            Self::P3PackedCpu => CrystallisProfileInfo {
                profile_id: "crystal-cpu",
                backend_family: "crystallis_cpu_i8",
                device_kind: "cpu",
                arith_label: "p3_i8_m4n2",
                placement_label: "host_ram_f16_embed",
                experimental_only: false,
                rejected: false,
                notes: "C01 packed CPU int8 AVX2 M=4 N=2 (~39 MiB active trunk).",
            },
            Self::P5ProjCpu => CrystallisProfileInfo {
                profile_id: "crystal-cpu-ingest",
                backend_family: "crystallis_cpu_proj_f32",
                device_kind: "cpu",
                arith_label: "p5_proj_local_f32",
                placement_label: "host_ram_f16_embed",
                experimental_only: false,
                rejected: false,
                notes: "C01 projection-local FP32 CPU encoder matching C6B reference closely for bulk CPU ingest.",
            },
            Self::P1C00Cpu => CrystallisProfileInfo {
                profile_id: "crystal-cpu-p1",
                backend_family: "crystallis_cpu_i8_predecessor",
                device_kind: "cpu",
                arith_label: "p1_c00_i8",
                placement_label: "host_ram_f16_embed",
                experimental_only: true,
                rejected: false,
                notes: "Preserved C00 CPU packed int8 predecessor (diagnostic).",
            },
            Self::P2AuditedCpu => CrystallisProfileInfo {
                profile_id: "crystal-cpu-p2",
                backend_family: "crystallis_cpu_i8",
                device_kind: "cpu",
                arith_label: "p2_audited_i8",
                placement_label: "host_ram_f16_embed",
                experimental_only: true,
                rejected: false,
                notes: "Preserved C01 audited int8 scalar-tiling baseline (diagnostic).",
            },
            Self::G1SimtHost => CrystallisProfileInfo {
                profile_id: "crystal-g1",
                backend_family: "crystallis_gpu_simt",
                device_kind: "cuda",
                arith_label: "g1_simt",
                placement_label: "host_pinned_async_f16",
                experimental_only: true,
                rejected: false,
                notes: "Preserved G1 SIMT Q4 CUDA baseline (diagnostic).",
            },
            Self::G2ReconCublas => CrystallisProfileInfo {
                profile_id: "crystal-g2",
                backend_family: "crystallis_gpu_recon",
                device_kind: "cuda",
                arith_label: "g2_recon_cublas",
                placement_label: "host_pinned_async_f16",
                experimental_only: true,
                rejected: false,
                notes: "Preserved G2 full-trunk FP16 reconstruction + cuBLAS baseline (diagnostic).",
            },
            Self::P6PairActLut => CrystallisProfileInfo {
                profile_id: "crystal-p6",
                backend_family: "crystallis_cpu_pair_lut",
                device_kind: "cpu",
                arith_label: "p6_pair_act_lut",
                placement_label: "host_ram_f16_embed",
                experimental_only: true,
                rejected: true,
                notes: "REJECTED C01 candidate: pair-LUT i16 overflow/quantization collapse (measured cos ~0.002).",
            },
        }
    }

    pub fn is_gpu(self) -> bool {
        self.info().device_kind == "cuda"
    }

    pub fn producer_id(self) -> String {
        let inf = self.info();
        format!("crystallis-c01/{}:{}", inf.profile_id, inf.arith_label)
    }

    pub fn configuration_sha256(self, model_root: &Path, c6b_blake3: &str) -> String {
        let inf = self.info();
        let canonical = serde_json::json!({
            "schema": "orraea.crystallis.config/v1",
            "model_id": FROZEN_MODEL_ID,
            "model_root_name": model_root.file_name().and_then(|s| s.to_str()).unwrap_or("jina-embeddings-v5-text-nano-retrieval"),
            "profile_id": inf.profile_id,
            "backend_family": inf.backend_family,
            "device_kind": inf.device_kind,
            "arith_label": inf.arith_label,
            "placement_label": inf.placement_label,
            "c6b_blake3": c6b_blake3,
            "max_seq_len": MAX_SEQ_LEN,
            "rotation_seed": DEFAULT_ROTATION_SEED,
            "mrl_supported_dims": [768, 512, 256],
            "pooling": "last_token",
            "normalization": "unit_l2",
        });
        let mut h = Sha256::new();
        h.update(canonical.to_string().as_bytes());
        hex_lower(&h.finalize())
    }
}

pub fn hex_lower(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut s = String::with_capacity(bytes.len() * 2);
    for &b in bytes {
        s.push(HEX[(b >> 4) as usize] as char);
        s.push(HEX[(b & 0x0f) as usize] as char);
    }
    s
}

pub fn compute_ql_blake3(qls: &[QLayer7]) -> String {
    let mut h = blake3::Hasher::new();
    for (q, k, v, o, g, u, d) in qls {
        for m in [q, k, v, o, g, u, d] {
            h.update(&m.packed_codes);
            for &s in &m.scales_f16 {
                h.update(&s.to_le_bytes());
            }
        }
    }
    h.finalize().to_hex().to_string()
}

/// Verified C6B quantized weight bundle (`c6b_frozen_v1.crbin`).
pub struct FrozenC6bBundle {
    pub blake3_hex: String,
    pub layers: Vec<QLayer7>,
}

#[derive(Serialize, Deserialize)]
struct MatrixHeader {
    out_dim: usize,
    in_dim: usize,
    bits: u8,
    group_size: usize,
    rotated: bool,
    codebook: ScalarCodebook,
    scale_mode: ScaleOptMode,
    packed_len: usize,
    scales_len: usize,
    stats: MatrixQuantStats,
}

impl FrozenC6bBundle {
    /// Reads and strictly verifies `cache_dir/c6b_frozen_v1.crbin` against `FROZEN_C6B_BLAKE3`.
    pub fn load_verified(cache_dir: &Path) -> Result<Self, CrystallisRuntimeError> {
        let path = cache_dir.join(C6B_BUNDLE_FILENAME);
        let bytes = fs::read(&path).map_err(|e| {
            CrystallisRuntimeError::Custody(format!(
                "failed reading verified C6B bundle {}: {e}",
                path.display()
            ))
        })?;
        Self::from_bytes_verified(&bytes)
    }

    pub fn from_bytes_verified(bytes: &[u8]) -> Result<Self, CrystallisRuntimeError> {
        if bytes.len() < 8 + 4 + 64 + 4 || &bytes[0..8] != CRBIN_MAGIC {
            return Err(CrystallisRuntimeError::Custody(
                "invalid C6B bundle magic header".into(),
            ));
        }
        let mut cursor = 8usize;
        let version = u32::from_le_bytes(bytes[cursor..cursor + 4].try_into().unwrap());
        cursor += 4;
        if version != CRBIN_VERSION {
            return Err(CrystallisRuntimeError::Custody(format!(
                "unsupported C6B bundle version {version}"
            )));
        }
        let recorded_hex = std::str::from_utf8(&bytes[cursor..cursor + 64])
            .map_err(|e| CrystallisRuntimeError::Custody(format!("bad header digest utf8: {e}")))?
            .to_owned();
        cursor += 64;
        if recorded_hex != FROZEN_C6B_BLAKE3 {
            return Err(CrystallisRuntimeError::Custody(format!(
                "C6B bundle digest mismatch: recorded {recorded_hex}, expected {FROZEN_C6B_BLAKE3}"
            )));
        }
        let layer_count = u32::from_le_bytes(bytes[cursor..cursor + 4].try_into().unwrap()) as usize;
        cursor += 4;
        if layer_count != NUM_LAYERS {
            return Err(CrystallisRuntimeError::Custody(format!(
                "C6B bundle layer count {layer_count} != {NUM_LAYERS}"
            )));
        }

        let mut layers = Vec::with_capacity(NUM_LAYERS);
        for _ in 0..NUM_LAYERS {
            let mut mats = Vec::with_capacity(7);
            for _ in 0..7 {
                if cursor + 4 > bytes.len() {
                    return Err(CrystallisRuntimeError::Custody("truncated matrix header len".into()));
                }
                let hlen = u32::from_le_bytes(bytes[cursor..cursor + 4].try_into().unwrap()) as usize;
                cursor += 4;
                if cursor + hlen > bytes.len() {
                    return Err(CrystallisRuntimeError::Custody("truncated matrix header json".into()));
                }
                let hdr: MatrixHeader = serde_json::from_slice(&bytes[cursor..cursor + hlen])
                    .map_err(|e| CrystallisRuntimeError::Serde(format!("decode header: {e}")))?;
                cursor += hlen;
                if cursor + hdr.packed_len + hdr.scales_len * 2 > bytes.len() {
                    return Err(CrystallisRuntimeError::Custody("truncated matrix payload".into()));
                }
                let packed_codes = bytes[cursor..cursor + hdr.packed_len].to_vec();
                cursor += hdr.packed_len;
                let mut scales_f16 = Vec::with_capacity(hdr.scales_len);
                for chunk in bytes[cursor..cursor + hdr.scales_len * 2].chunks_exact(2) {
                    scales_f16.push(u16::from_le_bytes([chunk[0], chunk[1]]));
                }
                cursor += hdr.scales_len * 2;
                mats.push(QuantizedLinear {
                    out_dim: hdr.out_dim,
                    in_dim: hdr.in_dim,
                    bits: hdr.bits,
                    group_size: hdr.group_size,
                    rotated: hdr.rotated,
                    codebook: hdr.codebook,
                    scale_mode: hdr.scale_mode,
                    packed_codes,
                    scales_f16,
                    qjl_signs: None,
                    qjl_res_norm_f16: None,
                    stats: hdr.stats,
                });
            }
            let mut it = mats.into_iter();
            layers.push((
                it.next().unwrap(),
                it.next().unwrap(),
                it.next().unwrap(),
                it.next().unwrap(),
                it.next().unwrap(),
                it.next().unwrap(),
                it.next().unwrap(),
            ));
        }
        if cursor != bytes.len() {
            return Err(CrystallisRuntimeError::Custody(format!(
                "trailing {} bytes in C6B bundle",
                bytes.len() - cursor
            )));
        }

        let computed_hex = compute_ql_blake3(&layers);
        if computed_hex != FROZEN_C6B_BLAKE3 {
            return Err(CrystallisRuntimeError::Custody(format!(
                "C6B payload digest verification failed: computed {computed_hex} != {FROZEN_C6B_BLAKE3}"
            )));
        }

        Ok(Self {
            blake3_hex: computed_hex,
            layers,
        })
    }

    pub fn to_bytes(&self) -> Result<Vec<u8>, CrystallisRuntimeError> {
        let mut out = Vec::with_capacity(20 * 1024 * 1024);
        out.extend_from_slice(CRBIN_MAGIC);
        out.extend_from_slice(&CRBIN_VERSION.to_le_bytes());
        if self.blake3_hex.len() != 64 {
            return Err(CrystallisRuntimeError::Custody("invalid blake3 digest len".into()));
        }
        out.extend_from_slice(self.blake3_hex.as_bytes());
        out.extend_from_slice(&(self.layers.len() as u32).to_le_bytes());

        for (q, k, v, o, g, u, d) in &self.layers {
            for m in [q, k, v, o, g, u, d] {
                let hdr = MatrixHeader {
                    out_dim: m.out_dim,
                    in_dim: m.in_dim,
                    bits: m.bits,
                    group_size: m.group_size,
                    rotated: m.rotated,
                    codebook: m.codebook.clone(),
                    scale_mode: m.scale_mode,
                    packed_len: m.packed_codes.len(),
                    scales_len: m.scales_f16.len(),
                    stats: m.stats.clone(),
                };
                let hdr_bytes = serde_json::to_vec(&hdr)
                    .map_err(|e| CrystallisRuntimeError::Serde(format!("encode header: {e}")))?;
                out.extend_from_slice(&(hdr_bytes.len() as u32).to_le_bytes());
                out.extend_from_slice(&hdr_bytes);
                out.extend_from_slice(&m.packed_codes);
                for &s in &m.scales_f16 {
                    out.extend_from_slice(&s.to_le_bytes());
                }
            }
        }
        Ok(out)
    }

    /// Reconstructs and verifies the frozen C6B bundle from pinned Jina FP16 weights and the
    /// disjoint C01 calibration corpus, then writes `cache_dir/c6b_frozen_v1.crbin` atomically.
    pub fn materialize_and_verify(
        model_root: &Path,
        hybrid_corpus_root: &Path,
        cache_dir: &Path,
    ) -> Result<Self, CrystallisRuntimeError> {
        let ckpt = JinaFp16Checkpoint::open(model_root)?;
        let (_, _, _, fp16_layers) = ckpt.load_all_layers_f32()?;
        let rot_768 = SignedBlockHadamard::new(HIDDEN_SIZE, 256, DEFAULT_ROTATION_SEED);
        let rot_3072 = SignedBlockHadamard::new(INTERMEDIATE_SIZE, 256, DEFAULT_ROTATION_SEED);
        let tok = load_jina_tokenizer(model_root, MAX_SEQ_LEN)?;
        let host_rot = CpuHostModel::from_checkpoint(&ckpt, Some(rot_768.clone()), Some(rot_3072.clone()))?;

        let cal_texts = load_disjoint_calibration_texts(hybrid_corpus_root)?;
        let cal_ids = tokenize_texts(&tok, &cal_texts)?;
        let mut cal_stats = CalibrationStats::new();
        let mut scratch = CpuScratch::default();
        for ch in cal_ids.chunks(8) {
            let slices: Vec<&[u32]> = ch.iter().map(Vec::as_slice).collect();
            let _ = host_rot.forward_varlen(
                CpuTrunk::ExactOrReconstructed(&fp16_layers),
                &slices,
                HIDDEN_SIZE,
                8,
                &mut scratch,
                Some(&mut cal_stats),
                None,
            );
        }

        let mut bus_cov_rot = Vec::with_capacity(NUM_LAYERS);
        for l in 0..NUM_LAYERS {
            let mut row = Vec::with_capacity(4);
            for b in 0..4 {
                let (_d, blks) = cal_stats.layers[l][b].finalized_diag_and_blocks();
                let rr = if b == 3 { &rot_3072 } else { &rot_768 };
                let rblks: Vec<Vec<f64>> = blks
                    .iter()
                    .enumerate()
                    .map(|(bi, blk)| rr.rotate_covariance_block_f64(bi, blk))
                    .collect();
                row.push(rblks);
            }
            bus_cov_rot.push(row);
        }

        let cb = ScalarCodebook::gaussian_lloyd_max(4);
        let mut qls = Vec::with_capacity(NUM_LAYERS);
        for l in 0..NUM_LAYERS {
            let build = |kind: ProjKind| -> QuantizedLinear {
                let w = fp16_layers[l].proj(kind);
                let rot = if w.in_dim == 768 { &rot_768 } else { &rot_3072 };
                let bus_idx = match kind {
                    ProjKind::Q | ProjKind::K | ProjKind::V => 0,
                    ProjKind::O => 1,
                    ProjKind::Gate | ProjKind::Up => 2,
                    ProjKind::Down => 3,
                };
                let b_rot = &bus_cov_rot[l][bus_idx];
                let cfg = QuantConfig {
                    bits: 4,
                    group_size: 256,
                    rotate: true,
                    codebook_kind: cb.kind,
                    scale_mode: ScaleOptMode::ActivationBlockCov,
                    opt_iters: 8,
                    qjl_residual: false,
                    round_scale_to_f16: true,
                    seed: DEFAULT_ROTATION_SEED,
                };
                quantize_linear_matrix(w, &cfg, Some(rot), cb.clone(), None, Some(b_rot.as_slice()))
            };
            qls.push((
                build(ProjKind::Q),
                build(ProjKind::K),
                build(ProjKind::V),
                build(ProjKind::O),
                build(ProjKind::Gate),
                build(ProjKind::Up),
                build(ProjKind::Down),
            ));
        }

        let blake3_hex = compute_ql_blake3(&qls);
        if blake3_hex != FROZEN_C6B_BLAKE3 {
            return Err(CrystallisRuntimeError::Custody(format!(
                "materialized C6B hash mismatch: {blake3_hex} != {FROZEN_C6B_BLAKE3}"
            )));
        }

        let bundle = Self { blake3_hex, layers: qls };
        let encoded = bundle.to_bytes()?;
        fs::create_dir_all(cache_dir)?;
        let final_path = cache_dir.join(C6B_BUNDLE_FILENAME);
        let tmp_path = cache_dir.join(format!("{C6B_BUNDLE_FILENAME}.tmp"));
        {
            let mut f = File::create(&tmp_path)?;
            f.write_all(&encoded)?;
            f.sync_all()?;
        }
        if final_path.exists() {
            fs::remove_file(&final_path)?;
        }
        fs::rename(&tmp_path, &final_path)?;
        Ok(bundle)
    }
}

pub fn load_disjoint_calibration_texts(model_corpus_dir: &Path) -> Result<Vec<String>, CrystallisRuntimeError> {
    let mut texts = Vec::new();
    let probes_path = model_corpus_dir.join("queries").join("dev_probes_h1_c3_calibration.json");
    let raw = fs::read_to_string(&probes_path)?;
    let val: serde_json::Value =
        serde_json::from_str(&raw).map_err(|e| CrystallisRuntimeError::Serde(e.to_string()))?;
    if let Some(arr) = val["probes"].as_array() {
        for p in arr {
            if let Some(t) = p["text"].as_str() {
                texts.push(format!("Query: {t}"));
            }
        }
    }

    let mut excluded_ids = HashSet::new();
    for qfn in [
        "dev_queries_h0.json",
        "dev_queries_h0_scale.json",
        "dev_queries_b3_fresh_dev.json",
        "dev_queries_p3_fresh_dev.json",
    ] {
        if let Ok(qraw) = fs::read_to_string(model_corpus_dir.join("queries").join(qfn))
            && let Ok(qv) = serde_json::from_str::<serde_json::Value>(&qraw)
            && let Some(arr) = qv["queries"].as_array()
        {
            for q in arr {
                for key in ["relevant_span_ids", "superseded_span_ids", "superseded_or_wrong_version_span_ids"] {
                    if let Some(ids) = q[key].as_array() {
                        for id in ids {
                            if let Some(s) = id.as_str() {
                                excluded_ids.insert(s.to_owned());
                            }
                        }
                    }
                }
            }
        }
    }

    let h0_scale_raw = fs::read_to_string(model_corpus_dir.join("corpus").join("h0_scale_corpus.json"))?;
    let h0_scale: serde_json::Value =
        serde_json::from_str(&h0_scale_raw).map_err(|e| CrystallisRuntimeError::Serde(e.to_string()))?;
    if let Some(spans) = h0_scale["spans"].as_array() {
        for sp in spans.iter().step_by(43) {
            if texts.len() >= 64 {
                break;
            }
            if let (Some(id), Some(txt)) = (sp["span_id"].as_str(), sp["text"].as_str())
                && !excluded_ids.contains(id)
            {
                texts.push(format!("Document: {txt}"));
            }
        }
    }
    Ok(texts)
}

pub fn load_jina_tokenizer(model_root: &Path, max_length: usize) -> Result<Tokenizer, CrystallisRuntimeError> {
    let tok_path = model_root.join("tokenizer.json");
    let mut tok = Tokenizer::from_file(&tok_path)
        .map_err(|e| CrystallisCoreError::Tokenizer(format!("load tokenizer: {e}")))?;
    tok.with_padding(None);
    tok.with_truncation(Some(TruncationParams {
        max_length,
        strategy: TruncationStrategy::LongestFirst,
        stride: 0,
        direction: TruncationDirection::Right,
    }))
    .map_err(|e| CrystallisCoreError::Tokenizer(format!("truncation config: {e}")))?;
    Ok(tok)
}

pub fn tokenize_texts(tok: &Tokenizer, texts: &[String]) -> Result<Vec<Vec<u32>>, CrystallisRuntimeError> {
    let refs: Vec<&str> = texts.iter().map(String::as_str).collect();
    let encs = tok
        .encode_batch_fast(refs, true)
        .map_err(|e| CrystallisCoreError::Tokenizer(format!("encode_batch_fast: {e}")))?;
    Ok(encs
        .into_iter()
        .map(|e| {
            let mut ids = e.get_ids().to_vec();
            if ids.is_empty() {
                ids.push(0);
            }
            ids
        })
        .collect())
}

fn load_layer_norms_only(ckpt: &JinaFp16Checkpoint) -> Result<Vec<F32LayerWeights>, CrystallisRuntimeError> {
    let empty_weight = || F32LinearWeight {
        out_dim: 0,
        in_dim: 0,
        data: Vec::new(),
    };
    let mut out = Vec::with_capacity(NUM_LAYERS);
    for l in 0..NUM_LAYERS {
        out.push(F32LayerWeights {
            in_norm: ckpt.read_f16_as_f32(&format!("model.layers.{l}.input_layernorm.weight"))?,
            q: empty_weight(),
            k: empty_weight(),
            v: empty_weight(),
            o: empty_weight(),
            post_norm: ckpt.read_f16_as_f32(&format!("model.layers.{l}.post_attention_layernorm.weight"))?,
            gate: empty_weight(),
            up: empty_weight(),
            down: empty_weight(),
        });
    }
    Ok(out)
}

enum LoadedBackend {
    Unloaded,
    Gpu {
        engine: TensorCrystalEngine,
    },
    Cpu {
        host: CpuHostModel,
        layers: Vec<C01PackedLayer>,
        scratch: CpuScratch,
        active_bytes: usize,
        threads: usize,
    },
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RuntimeLifecycleReport {
    pub profile_id: String,
    pub state: LifecycleState,
    pub c6b_blake3: String,
    pub configuration_sha256: String,
    pub load_count: u64,
    pub evict_count: u64,
    pub last_load_ms: f64,
    pub cpu_active_trunk_bytes: usize,
    pub gpu_telemetry: Option<GpuVramTelemetry>,
}

pub struct CrystallisRuntime {
    pub profile: CrystallisProfile,
    pub model_root: PathBuf,
    pub cache_dir: PathBuf,
    pub c6b_blake3: String,
    pub configuration_sha256: String,
    tokenizer: Tokenizer,
    backend: LoadedBackend,
    load_count: u64,
    evict_count: u64,
    last_load_ms: f64,
    cpu_active_trunk_bytes: usize,
    last_gpu_telemetry: Option<GpuVramTelemetry>,
}

impl CrystallisRuntime {
    /// Opens a CRYSTALLIS runtime using a pre-verified `c6b_frozen_v1.crbin` bundle in `cache_dir`.
    /// Fails closed on rejected candidates (`P6PairActLut`) or C6B hash mismatches.
    pub fn open(
        profile: CrystallisProfile,
        model_root: &Path,
        cache_dir: &Path,
    ) -> Result<Self, CrystallisRuntimeError> {
        if profile.info().rejected {
            return Err(CrystallisRuntimeError::RejectedCandidate(format!(
                "profile '{}' is permanently rejected ({})",
                profile.info().profile_id,
                profile.info().notes
            )));
        }
        if !model_root.join("onnx").join("model_fp16.onnx_data").exists() {
            return Err(CrystallisRuntimeError::Custody(format!(
                "missing Jina FP16 weights under {}",
                model_root.display()
            )));
        }
        // Fail fast on custody verification before allocating GPU/CPU trunks.
        let bundle = FrozenC6bBundle::load_verified(cache_dir)?;
        let tokenizer = load_jina_tokenizer(model_root, MAX_SEQ_LEN)?;
        let c6b_blake3 = bundle.blake3_hex.clone();
        let configuration_sha256 = profile.configuration_sha256(model_root, &c6b_blake3);

        let mut rt = Self {
            profile,
            model_root: model_root.to_path_buf(),
            cache_dir: cache_dir.to_path_buf(),
            c6b_blake3,
            configuration_sha256,
            tokenizer,
            backend: LoadedBackend::Unloaded,
            load_count: 0,
            evict_count: 0,
            last_load_ms: 0.0,
            cpu_active_trunk_bytes: 0,
            last_gpu_telemetry: None,
        };
        rt.load_from_bundle(&bundle)?;
        Ok(rt)
    }

    pub fn lifecycle_state(&self) -> LifecycleState {
        match (&self.backend, self.evict_count) {
            (LoadedBackend::Unloaded, 0) => LifecycleState::Cold,
            (LoadedBackend::Unloaded, _) => LifecycleState::Evicted,
            _ => LifecycleState::Warm,
        }
    }

    pub fn report(&self) -> RuntimeLifecycleReport {
        RuntimeLifecycleReport {
            profile_id: self.profile.info().profile_id.to_owned(),
            state: self.lifecycle_state(),
            c6b_blake3: self.c6b_blake3.clone(),
            configuration_sha256: self.configuration_sha256.clone(),
            load_count: self.load_count,
            evict_count: self.evict_count,
            last_load_ms: self.last_load_ms,
            cpu_active_trunk_bytes: self.cpu_active_trunk_bytes,
            gpu_telemetry: self.last_gpu_telemetry.clone(),
        }
    }

    pub fn supports_dim(&self, dim: usize) -> bool {
        matches!(dim, 768 | 512 | 256)
    }

    pub fn evict(&mut self) {
        if !matches!(self.backend, LoadedBackend::Unloaded) {
            self.backend = LoadedBackend::Unloaded;
            self.evict_count += 1;
        }
    }

    pub fn ensure_warm(&mut self) -> Result<(), CrystallisRuntimeError> {
        if matches!(self.backend, LoadedBackend::Unloaded) {
            let bundle = FrozenC6bBundle::load_verified(&self.cache_dir)?;
            self.load_from_bundle(&bundle)?;
        }
        Ok(())
    }

    fn load_from_bundle(&mut self, bundle: &FrozenC6bBundle) -> Result<(), CrystallisRuntimeError> {
        let t0 = Instant::now();
        let ckpt = JinaFp16Checkpoint::open(&self.model_root)?;
        let norms = load_layer_norms_only(&ckpt)?;
        let rot_768 = SignedBlockHadamard::new(HIDDEN_SIZE, 256, DEFAULT_ROTATION_SEED);
        let rot_3072 = SignedBlockHadamard::new(INTERMEDIATE_SIZE, 256, DEFAULT_ROTATION_SEED);

        match self.profile {
            CrystallisProfile::G5CompactHost
            | CrystallisProfile::G3IngestHost
            | CrystallisProfile::G5DeviceResident
            | CrystallisProfile::G1SimtHost
            | CrystallisProfile::G2ReconCublas => {
                let (mode, placement) = match self.profile {
                    CrystallisProfile::G5CompactHost => {
                        (GpuArithMode::G5TensorCrystal, GpuEmbedPlacement::HostPinnedAsyncF16)
                    }
                    CrystallisProfile::G3IngestHost => {
                        (GpuArithMode::G3ProjLocal, GpuEmbedPlacement::HostPinnedAsyncF16)
                    }
                    CrystallisProfile::G5DeviceResident => {
                        (GpuArithMode::G5TensorCrystal, GpuEmbedPlacement::DeviceResidentF16)
                    }
                    CrystallisProfile::G1SimtHost => {
                        (GpuArithMode::G1Simt, GpuEmbedPlacement::HostPinnedAsyncF16)
                    }
                    CrystallisProfile::G2ReconCublas => {
                        (GpuArithMode::G2ReconCublas, GpuEmbedPlacement::HostPinnedAsyncF16)
                    }
                    _ => unreachable!(),
                };
                let ptx_dir = self.cache_dir.join("ptx");
                let engine = TensorCrystalEngine::load(
                    &ckpt,
                    &bundle.layers,
                    &norms,
                    &rot_768,
                    &rot_3072,
                    mode,
                    placement,
                    &ptx_dir,
                )?;
                self.last_gpu_telemetry = Some(engine.telemetry.clone());
                self.cpu_active_trunk_bytes = 0;
                self.backend = LoadedBackend::Gpu { engine };
            }
            CrystallisProfile::P3PackedCpu
            | CrystallisProfile::P5ProjCpu
            | CrystallisProfile::P1C00Cpu
            | CrystallisProfile::P2AuditedCpu => {
                let flavor = match self.profile {
                    CrystallisProfile::P3PackedCpu => C01CpuFlavor::P3I8M4N2,
                    CrystallisProfile::P5ProjCpu => C01CpuFlavor::P5ProjLocalF32,
                    CrystallisProfile::P1C00Cpu => C01CpuFlavor::P1C00I8,
                    CrystallisProfile::P2AuditedCpu => C01CpuFlavor::P2AuditedI8,
                    _ => unreachable!(),
                };
                let (layers, active_bytes) = build_c01_cpu_layers(&bundle.layers, &norms, flavor);
                let host = CpuHostModel::from_checkpoint(&ckpt, Some(rot_768), Some(rot_3072))?;
                let threads = std::thread::available_parallelism()
                    .map(|n| n.get().min(8))
                    .unwrap_or(8);
                self.cpu_active_trunk_bytes = active_bytes;
                self.last_gpu_telemetry = None;
                self.backend = LoadedBackend::Cpu {
                    host,
                    layers,
                    scratch: CpuScratch::default(),
                    active_bytes,
                    threads,
                };
            }
            CrystallisProfile::P6PairActLut => {
                return Err(CrystallisRuntimeError::RejectedCandidate(
                    "P6 PairActLut is permanently rejected".into(),
                ));
            }
        }

        self.load_count += 1;
        self.last_load_ms = t0.elapsed().as_secs_f64() * 1e3;
        Ok(())
    }

    pub fn embed_texts(
        &mut self,
        texts: &[String],
        target_dim: usize,
        use_cuda_graph: bool,
    ) -> Result<Vec<Vec<f32>>, CrystallisRuntimeError> {
        if !self.supports_dim(target_dim) {
            return Err(CrystallisRuntimeError::InvalidArg(format!(
                "unsupported MRL dimension {target_dim}; expected 768, 512, or 256"
            )));
        }
        if texts.is_empty() {
            return Ok(Vec::new());
        }
        self.ensure_warm()?;

        let token_seqs = tokenize_texts(&self.tokenizer, texts)?;
        let (max_seqs, max_toks) = if self.profile.is_gpu() {
            (DEFAULT_GPU_MICROBATCH_SEQS, DEFAULT_GPU_MICROBATCH_TOKENS)
        } else {
            (DEFAULT_CPU_MICROBATCH_SEQS, DEFAULT_CPU_MICROBATCH_TOKENS)
        };

        let mut out_vecs = Vec::with_capacity(token_seqs.len());
        let mut idx = 0usize;
        while idx < token_seqs.len() {
            let mut end = idx;
            let mut sum_toks = 0usize;
            while end < token_seqs.len() && (end - idx) < max_seqs {
                let slen = token_seqs[end].len().max(1);
                if end > idx && sum_toks + slen > max_toks {
                    break;
                }
                sum_toks += slen;
                end += 1;
            }
            let slice_refs: Vec<&[u32]> = token_seqs[idx..end].iter().map(Vec::as_slice).collect();
            let flat = match &mut self.backend {
                LoadedBackend::Gpu { engine } => {
                    engine.run_varlen(&slice_refs, target_dim, use_cuda_graph)?
                }
                LoadedBackend::Cpu {
                    host,
                    layers,
                    scratch,
                    threads,
                    ..
                } => {
                    let (vec, _bd) = host.forward_varlen(
                        CpuTrunk::C01Packed(layers),
                        &slice_refs,
                        target_dim,
                        *threads,
                        scratch,
                        None,
                        None,
                    );
                    vec
                }
                LoadedBackend::Unloaded => unreachable!(),
            };
            for row in flat.chunks_exact(target_dim) {
                out_vecs.push(row.to_vec());
            }
            idx = end;
        }
        Ok(out_vecs)
    }

    pub fn cpu_active_trunk_bytes(&self) -> Option<usize> {
        match &self.backend {
            LoadedBackend::Cpu { active_bytes, .. } => Some(*active_bytes),
            _ => None,
        }
    }
}

pub fn file_sha256_hex(path: &Path) -> Result<String, std::io::Error> {
    let mut f = File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buf = vec![0u8; 1 << 16];
    loop {
        let n = f.read(&mut buf)?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
    }
    Ok(hex_lower(&hasher.finalize()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn profile_lookup_and_rejected_p6() {
        assert_eq!(CrystallisProfile::from_id("crystal-compact"), Some(CrystallisProfile::G5CompactHost));
        assert_eq!(CrystallisProfile::from_id("crystal-ingest"), Some(CrystallisProfile::G3IngestHost));
        assert_eq!(CrystallisProfile::from_id("crystal-cpu"), Some(CrystallisProfile::P3PackedCpu));
        assert_eq!(CrystallisProfile::from_id("crystal-cpu-ingest"), Some(CrystallisProfile::P5ProjCpu));
        let p6 = CrystallisProfile::from_id("crystal-p6").expect("p6 preserved");
        assert!(p6.info().rejected);
        let err = CrystallisRuntime::open(
            p6,
            Path::new(DEFAULT_JINA_ROOT),
            Path::new(DEFAULT_C6B_CACHE_DIR),
        );
        assert!(matches!(err, Err(CrystallisRuntimeError::RejectedCandidate(_))));
    }

    #[test]
    fn config_hashes_are_distinct_across_backends() {
        let m = Path::new(DEFAULT_JINA_ROOT);
        let h_g5 = CrystallisProfile::G5CompactHost.configuration_sha256(m, FROZEN_C6B_BLAKE3);
        let h_g3 = CrystallisProfile::G3IngestHost.configuration_sha256(m, FROZEN_C6B_BLAKE3);
        let h_p3 = CrystallisProfile::P3PackedCpu.configuration_sha256(m, FROZEN_C6B_BLAKE3);
        let h_p5 = CrystallisProfile::P5ProjCpu.configuration_sha256(m, FROZEN_C6B_BLAKE3);
        assert_ne!(h_g5, h_g3);
        assert_ne!(h_g5, h_p3);
        assert_ne!(h_p3, h_p5);
    }

    #[test]
    fn corrupt_bundle_magic_or_digest_fails_closed() {
        let mut fake = Vec::new();
        fake.extend_from_slice(CRBIN_MAGIC);
        fake.extend_from_slice(&CRBIN_VERSION.to_le_bytes());
        fake.extend_from_slice(&vec![b'0'; 64]);
        fake.extend_from_slice(&(NUM_LAYERS as u32).to_le_bytes());
        let err = FrozenC6bBundle::from_bytes_verified(&fake);
        assert!(matches!(err, Err(CrystallisRuntimeError::Custody(_))));
    }
}
