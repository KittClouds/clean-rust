//! Native image generation for Phoenix: a Rust owner around stable-diffusion.cpp.
//!
//! The worker is the pinned `sd-cli` executable. Phoenix owns everything around
//! it: the exact model files (checked against published SHA-256 before a job
//! starts), argument construction, progress, cancellation, output validation,
//! and a receipt next to every image recording the prompt, seed, settings and
//! model identity.
//!
//! Residency: `sd-cli` keeps no state between invocations, so a job loads its
//! models, generates, and exits. That releases all VRAM and RAM by construction,
//! which is the lifecycle the gate test verified. A resident `sd-server` would
//! shave the ~5 s model load per job; it is a later slice.

mod job;
mod verify;

pub use job::{
    build_args, parse_progress, preflight, start, verify_png, ImageJob, JobError, JobOutcome,
    OutputInfo, Progress, Receipt, ReceiptModel, Settings, RECEIPT_CONTRACT,
};
pub use verify::{verify_models, HashMode, ModelError, Pin, VerifiedFile, VerifiedModels};

use std::path::PathBuf;

/// How the text encoder is placed. `Cpu` is the default: on a 12 GB card it
/// keeps the sd-cli footprint near 8 GB of VRAM, measured on 2026-10-11.
/// `Gpu` is faster when RAM is short-handed and VRAM is free.
#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum EncoderPlacement {
    Cpu,
    Gpu,
}

impl EncoderPlacement {
    /// Process RAM that must be free before a job starts, in MiB.
    pub const fn required_ram_mib(self) -> u64 {
        match self {
            Self::Cpu => 6_000,
            Self::Gpu => 1_500,
        }
    }

    /// VRAM that must be free before a job starts, in MiB.
    pub const fn required_vram_mib(self) -> u64 {
        match self {
            Self::Cpu => 6_000,
            Self::Gpu => 10_000,
        }
    }
}

/// Where the worker and its models live.
#[derive(Clone, Debug)]
pub struct Runtime {
    /// The `sd-cli.exe` from the pinned stable-diffusion.cpp release.
    pub sd_cli: PathBuf,
    /// Directory holding the three model files named in [`PINS`].
    pub model_dir: PathBuf,
}

/// Pinned model files for Qwen Image 2.1 Q4_K_M. Hashes are the Hugging Face
/// LFS SHA-256 values; see the 2026-10-11 gate notes.
pub const PINS: [Pin; 3] = [
    Pin {
        role: "denoiser",
        file: "qwen-image-2.1-Q4_K_M.gguf",
        size: 4_199_565_024,
        sha256: "631d532e7ca71e8d90a87c71d3699761a812039d22e3370e87498d87754660fe",
        source: "unsloth/Qwen-Image-2.1-GGUF",
    },
    Pin {
        role: "text-encoder",
        file: "Qwen3-VL-8B-Instruct-UD-Q4_K_XL.gguf",
        size: 5_148_699_488,
        sha256: "e3d1a6e87c5cb31e054f2c3bc0dd82ffde052f613de5eef3665b7bd33c9b703e",
        source: "unsloth/Qwen3-VL-8B-Instruct-GGUF",
    },
    Pin {
        role: "vae",
        file: "qwen_image_2.1_vae_bf16.safetensors",
        size: 675_508_656,
        sha256: "71879ffd5321e6d10c3c87513e2b474b1252efa7f3dec2969214a9bf06a6dd5c",
        source: "unsloth/Qwen-Image-2.1-FP8",
    },
];

/// Model state as Phoenix shows it.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ModelState {
    /// Nothing is loaded and nothing has been verified this session.
    Unloaded,
    /// Files present with the pinned sizes (full hash not yet checked).
    Verified,
    /// Full SHA-256 check passed for every file.
    Pinned,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pins_are_the_gate_tested_files() {
        assert_eq!(PINS.len(), 3);
        let total: u64 = PINS.iter().map(|pin| pin.size).sum();
        assert_eq!(total, 4_199_565_024 + 5_148_699_488 + 675_508_656);
        for pin in PINS {
            assert_eq!(pin.sha256.len(), 64, "{}", pin.file);
            assert!(pin.sha256.bytes().all(|b| b.is_ascii_hexdigit()));
        }
    }

    #[test]
    fn cpu_encoder_needs_more_ram_and_less_vram_than_gpu() {
        assert!(EncoderPlacement::Cpu.required_ram_mib() > EncoderPlacement::Gpu.required_ram_mib());
        assert!(EncoderPlacement::Cpu.required_vram_mib() < EncoderPlacement::Gpu.required_vram_mib());
    }
}
