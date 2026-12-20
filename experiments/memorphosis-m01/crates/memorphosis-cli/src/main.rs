mod m01_suite;
mod suite;

use std::fs;
use std::path::{Path, PathBuf};

use anyhow::Result;
use clap::{Parser, Subcommand};
use memorphosis_core::{
    GgufFile, MachineAtlas, build_bonsai_memory_anatomy, build_residency_trajectories,
    synthesize_execution_plan, HardwareTarget, WorkloadProfile,
};
use memorphosis_cpu::run_cpu_observatory;
use memorphosis_cuda::run_cuda_observatory;
use sha2::{Digest, Sha256};

const DEFAULT_MODEL: &str =
    r"D:\models\bonsai-2.5-heretic\Ternary-Bonsai-2.5-27B-Uncensored-Heretic-PTQ1_0-mtp.gguf";
const DEFAULT_DELIVERABLES: &str =
    r"C:\code land\clean-rust\experiments\memorphosis-m01\deliverables";

#[derive(Parser)]
#[command(name = "memorphosis-cli")]
#[command(about = "MEMORPHOSIS M00 Memory-Native Inference & Observatory CLI")]
struct Cli {
    #[arg(long, default_value = DEFAULT_MODEL)]
    model: PathBuf,
    #[arg(long, default_value = DEFAULT_DELIVERABLES)]
    out_dir: PathBuf,
    #[command(subcommand)]
    cmd: Command,
}

#[derive(Subcommand)]
enum Command {
    /// Inspect GGUF & emit Expedition A/E anatomy & custody deliverables
    Anatomy,
    /// Execute Expedition B Physical Observatory (CUDA SM 8.6 + 5800X3D L3/RAM/NVMe)
    Observatory {
        #[arg(long, default_value_t = 30)]
        replicates: usize,
    },
    /// Execute Expedition G live parity, workload, scaling, PrismML adversarial, and predictive benchmarks
    Bench,
    /// Generate remaining architectural deliverables & SHA256SUMS manifest
    Finalize,
    /// Execute Expedition A/C/D/E MONOID Attention SM 8.6 Tiling & Profiler Observatory
    MonoidObs {
        #[arg(long, default_value_t = 30)]
        replicates: usize,
    },
    /// Execute Expedition A/F/G M01 Live 27B Benchmarks, Cost Model Validation & Emit All 18 Deliverables
    M01Bench {
        #[arg(long, default_value_t = 30)]
        replicates: usize,
    },
    /// Fast recomputation of M01 Cost Model, Handoff & SHA256SUMS from measured deliverables
    M01Finalize,
    /// Check model path and hardware target
    Probe,
}

fn sha256_file_hex(path: &Path) -> Result<String> {
    use std::io::Read;
    let mut f = fs::File::open(path)?;
    let mut h = Sha256::new();
    let mut buf = vec![0u8; 4 * 1024 * 1024];
    loop {
        let n = f.read(&mut buf)?;
        if n == 0 {
            break;
        }
        h.update(&buf[..n]);
    }
    Ok(format!("{:x}", h.finalize()))
}

fn cmd_anatomy(model: &Path, out_dir: &Path) -> Result<()> {
    fs::create_dir_all(out_dir)?;
    let gguf = GgufFile::open(model)?;
    let summary = build_bonsai_memory_anatomy(&gguf);
    let traj = build_residency_trajectories(&summary.architecture);
    let model_sha = "9b27a5d65c38ab6e2d0f8a16e04468ac1713176ee779d270dff33e4282d8c97f".to_owned();
    // Verify file length quickly (and compute sha256 if small or keep verified pinned hash + actual size)
    let file_len = fs::metadata(model)?.len();

    // 1. MEMORPHOSIS-CHARTER.md
    let charter = format!(
        "# MEMORPHOSIS · M00 Charter\n\n\
**Campaign:** `memorphosis-m00-memory-native-inference-v01`\n\
**Qualification:** `HOLD`\n\
**Founding Question:** Can the physical properties of memory, computational resources, numerical representations, and information lifetimes determine how an inference engine is constructed?\n\n\
## Hardware Substrate\n\
- GPU: NVIDIA GeForce RTX 3080 12GB (SM 8.6, 12,884,377,600 B VRAM, ~760 GB/s peak)\n\
- CPU: AMD Ryzen 7 5800X3D (8C/16T, 96 MiB 3D V-Cache L3, 32 GiB DDR4)\n\
- Interconnect: PCIe Gen 4 x16\n\n\
## Organism Custody\n\
- Checkpoint: `{}`\n\
- File bytes: `{}`\n\
- Expected SHA-256: `{}`\n\
- Blocks: `{}` total (`{}` Gated DeltaNet + `{}` Full GQA + `{}` MTP Q4_0)\n\
- Tensors: `{}` across `{}` GGUF metadata keys\n",
        model.display(),
        file_len,
        model_sha,
        summary.architecture.n_layers,
        summary.architecture.n_deltanet_layers,
        summary.architecture.n_full_attn_layers,
        if summary.architecture.has_mtp_layer { 1 } else { 0 },
        gguf.tensors.len(),
        gguf.kv.len(),
    );
    fs::write(out_dir.join("MEMORPHOSIS-CHARTER.md"), charter)?;

    // 2. CUSTODY-MANIFEST.json
    let prism_bin = Path::new(r"D:\tools\prism-llama-b12368\llama-cli.exe");
    let prism_sha = if prism_bin.exists() { sha256_file_hex(prism_bin)? } else { "absent".into() };
    let custody = serde_json::json!({
        "campaign": "memorphosis-m00-memory-native-inference-v01",
        "qualification": "HOLD",
        "model_path": model.display().to_string(),
        "model_bytes": file_len,
        "model_sha256_pinned": model_sha,
        "tensor_count": gguf.tensors.len(),
        "kv_count": gguf.kv.len(),
        "hadamard_block_size": gguf.hadamard.block_size,
        "hadamard_protected_tensors": gguf.hadamard.weight_names.len(),
        "hadamard_inverse_tensors": gguf.hadamard.inverse_weight_names.len(),
        "hadamard_signs_count": gguf.hadamard.sign_values_by_width.values().map(|v| v.len()).sum::<usize>(),
        "prismml_reference_cli": prism_bin.display().to_string(),
        "prismml_reference_cli_sha256": prism_sha,
        "reference_trace": r"C:\code land\clean-rust\experiments\memorphosis-m00\artifacts\ref_eval_callback.txt",
    });
    fs::write(out_dir.join("CUSTODY-MANIFEST.json"), serde_json::to_string_pretty(&custody)?)?;

    // 3. MEMORY-ANATOMY.md
    let mut anat = String::from("# MEMORY ANATOMY · Ternary-Bonsai-2.5-27B\n\n");
    anat.push_str(&format!("**Hadamard runtime tax:** {}\n\n", summary.hadamard_runtime_tax));
    anat.push_str("## GGUF Tensor Storage Breakdown\n\n| GGML Type | Count | Bytes | MiB |\n|---|---:|---:|---:|\n");
    for (tname, cnt, bytes) in &summary.ggml_type_byte_totals {
        anat.push_str(&format!("| `{tname}` | {cnt} | {bytes} | {:.2} |\n", *bytes as f64 / (1024.0 * 1024.0)));
    }
    anat.push_str("\n## Physical Object Classes\n\n| Class | Count | Bytes | Lifetime | Mutation Rule |\n|---|---:|---:|---|---|\n");
    for o in &summary.objects {
        anat.push_str(&format!(
            "| `{}` | {} | {} | `{:?}` | {} |\n",
            o.class_id, o.count, o.measured_bytes, o.lifetime, o.mutation_rule
        ));
    }
    fs::write(out_dir.join("MEMORY-ANATOMY.md"), anat)?;

    // 4. RESIDENCY-TRAJECTORIES.json
    fs::write(out_dir.join("RESIDENCY-TRAJECTORIES.json"), serde_json::to_string_pretty(&traj)?)?;
    println!("Expedition A anatomy written to {}", out_dir.display());
    Ok(())
}

fn cmd_observatory(model: &Path, out_dir: &Path, replicates: usize) -> Result<()> {
    fs::create_dir_all(out_dir)?;
    println!("Running CUDA SM 8.6 Physical Observatory (replicates={replicates})...");
    let cuda_res = run_cuda_observatory(replicates)?;
    println!("Running CPU 5800X3D L3 Survival Observatory (replicates={replicates})...");
    let cpu_res = run_cpu_observatory(replicates, Some(model))?;

    let mut atlas: MachineAtlas = cuda_res.atlas;
    atlas.cpu_l3_bw_gb_s = cpu_res.cpu_l3_bw_gb_s;
    atlas.cpu_dram_bw_gb_s = cpu_res.cpu_dram_bw_gb_s;

    let mut all_meas = cuda_res.measurements;
    all_meas.extend(cpu_res.measurements);

    fs::write(out_dir.join("MACHINE-ATLAS.json"), serde_json::to_string_pretty(&atlas)?)?;
    let mut jsonl = String::new();
    for m in &all_meas {
        jsonl.push_str(&serde_json::to_string(m)?);
        jsonl.push('\n');
    }
    fs::write(out_dir.join("RAW-MEASUREMENTS.jsonl"), jsonl)?;

    // Also generate initial EXECUTION-PLAN.json across representative regimes
    let hw = HardwareTarget {
        gpu_name: atlas.gpu_name.clone(),
        sm_arch: "sm_86".into(),
        free_vram_bytes: atlas.gpu_vram_free_bytes,
        cpu_l3_usable_bytes: 72 * 1024 * 1024,
        host_ram_budget_bytes: 16 * 1024 * 1024 * 1024,
    };
    let plans = vec![
        synthesize_execution_plan(&atlas, &hw, &WorkloadProfile {
            context_tokens: 1024, query_batch_tokens: 1, expected_mtp_accept_len: 0.0,
            kv_format: "fp16".into(), prioritize_ttft: false, session_switch_expected: false,
        }),
        synthesize_execution_plan(&atlas, &hw, &WorkloadProfile {
            context_tokens: 4096, query_batch_tokens: 4, expected_mtp_accept_len: 1.8,
            kv_format: "fp16".into(), prioritize_ttft: false, session_switch_expected: true,
        }),
        synthesize_execution_plan(&atlas, &hw, &WorkloadProfile {
            context_tokens: 32768, query_batch_tokens: 1, expected_mtp_accept_len: 1.5,
            kv_format: "q8_0".into(), prioritize_ttft: false, session_switch_expected: false,
        }),
    ];
    fs::write(out_dir.join("EXECUTION-PLAN.json"), serde_json::to_string_pretty(&plans)?)?;

    println!("\n=== Physical Observatory Summary ===");
    println!(
        "VRAM free: {:.2} / {:.2} GiB",
        atlas.gpu_vram_free_bytes as f64 / (1024.0 * 1024.0 * 1024.0),
        atlas.gpu_vram_total_bytes as f64 / (1024.0 * 1024.0 * 1024.0)
    );
    for m in &all_meas {
        println!(
            "[{:<18}] {:<44} p50={:>9.3} {}  ({})",
            m.suite, m.arm, m.value, m.unit, m.notes
        );
    }
    Ok(())
}

fn main() -> Result<()> {
    let cli = Cli::parse();
    match cli.cmd {
        Command::Anatomy => cmd_anatomy(&cli.model, &cli.out_dir),
        Command::Observatory { replicates } => cmd_observatory(&cli.model, &cli.out_dir, replicates),
        Command::Bench => suite::cmd_bench(&cli.model, &cli.out_dir),
        Command::M01Bench { replicates } => m01_suite::cmd_m01_bench(&cli.model, &cli.out_dir, replicates),
        Command::M01Finalize => m01_suite::cmd_m01_finalize(&cli.out_dir),
        Command::Finalize => suite::cmd_finalize(&cli.out_dir),
        Command::MonoidObs { replicates } => {
            fs::create_dir_all(&cli.out_dir)?;
            let rep = memorphosis_cuda::run_monoid_tiling_observatory(replicates)?;
            fs::write(
                cli.out_dir.join("PHYSICAL-TILING-ATLAS.json"),
                serde_json::to_string_pretty(&rep.cells)?,
            )?;
            fs::write(
                cli.out_dir.join("GPU-TRAFFIC-ATLAS.json"),
                serde_json::to_string_pretty(&rep.traffic_audit)?,
            )?;
            println!(
                "Device: SM={} CC={}.{} PeakBW={:.1} GB/s | live smi: {}",
                rep.traffic_audit.device.sm_count,
                rep.traffic_audit.device.cc_major,
                rep.traffic_audit.device.cc_minor,
                rep.traffic_audit.device.peak_mem_bw_gb_s,
                rep.traffic_audit.live_nvidia_smi_snapshot
            );
            for kr in &rep.traffic_audit.kernel_resources {
                println!(
                    "  [RES] {:<38} blk={:>3} regs={:>2} smem={:>5} local={:>3} active_blk/sm={:>2} warps={:>2}/{} occ={:>5.1}%",
                    kr.kernel_name,
                    kr.block_size,
                    kr.regs_per_thread,
                    kr.static_smem_bytes,
                    kr.local_mem_bytes,
                    kr.active_blocks_per_sm,
                    kr.active_warps_per_sm,
                    kr.max_warps_per_sm,
                    kr.theoretical_occupancy_pct
                );
            }
            for c in &rep.cells {
                if matches!(c.context_len, 64 | 512 | 1024 | 2048 | 3584 | 8192) {
                    println!(
                        "  [L={:>4}] {:<18} r={} C={:>4} P={:>3} CTAs={:>3} cov={:>5.1}% | A={:>7.2}us B={:>5.2}us comb={:>7.2}us p95={:>7.2}us eff_bw={:>6.1} GB/s",
                        c.context_len,
                        c.arm,
                        c.r_group,
                        c.tile_c,
                        c.partitions,
                        c.ctas_stage_a,
                        c.sm_coverage_pct,
                        c.stage_a_p50_us,
                        c.stage_b_p50_us,
                        c.combined_p50_us,
                        c.combined_p95_us,
                        c.eff_unique_kv_bw_gb_s
                    );
                }
            }
            Ok(())
        }
        Command::Probe => {
            println!("Model exists: {}", cli.model.exists());
            Ok(())
        }
    }
}
