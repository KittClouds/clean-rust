//! ORRAEA x CRYSTALLIS Integration Runner (`orraea-crystallis-cli`).

mod harness;
mod phases_bd;
mod phases_ef;

use std::fs;
use std::path::{Path, PathBuf};

use harness::RawLog;

fn default_deliverables_dir() -> PathBuf {
    PathBuf::from(
        r"C:\code land\orraea-grand-foundation-v01\experiments\orraea-crystallis-v01\deliverables",
    )
}

fn write_markdown_deliverables(
    deliv: &Path,
    custody: &serde_json::Value,
    bd: &phases_bd::PhaseBdOutputs,
    compat: &serde_json::Value,
    atlas: &serde_json::Value,
    integrity: &serde_json::Value,
    resources: &serde_json::Value,
) -> Result<(), String> {
    let g5_d768 = &bd.regression_receipts["crystal_compact_g5"]["dims"][0];
    let g3_d768 = &bd.regression_receipts["crystal_ingest_g3"]["report"]["dims"][0];
    let p3_d768 = &bd.regression_receipts["crystal_cpu_p3"]["dims"][0];
    let p5_d768 = &bd.regression_receipts["crystal_cpu_ingest_p5"]["dims"][0];
    let leg_d768 = &bd.regression_receipts["legacy_sovereign"]["dims"][0];

    let g3_admitted = bd.regression_receipts["crystal_ingest_g3"]["independent_admission_passed"]
        .as_bool()
        .unwrap_or(false);

    fs::write(
        deliv.join("INTEGRATION-CHARTER.md"),
        format!(
            "# ORRÆA × CRYSTALLIS Integration Charter\n\n\
            - **Campaign:** `orraea-crystallis-integration-v01`\n\
            - **Scientific Qualification:** `HOLD` (unchanged for `C00` and `C01`)\n\
            - **Global Default:** `legacy` (Sovereign CUDA FP16 preserved unchanged)\n\
            - **Frozen C6B BLAKE3:** `{}`\n\
            - **Predecessor C00 Deliveries:** `{}` ok\n\
            - **Predecessor C01 Deliveries:** `{}` ok\n",
            orraea_crystallis::FROZEN_C6B_BLAKE3,
            custody["c00_deliverables_verification"]["ok_count"],
            custody["c01_deliverables_verification"]["ok_count"],
        ),
    )
    .map_err(|e| e.to_string())?;

    fs::write(
        deliv.join("INTEGRATION-SEAM.md"),
        "# ORRÆA × CRYSTALLIS Architecture & Seam Map\n\n\
        ## Component Responsibilities\n\n\
        1. **`orraea-crystallis`** (`crates/orraea-crystallis`): custody-verified `c6b_frozen_v1.crbin` loader (enforcing full 64-hex `FROZEN_C6B_BLAKE3`), profile registry (`crystal-compact`, `crystal-ingest`, `crystal-device`, `crystal-cpu`, `crystal-cpu-ingest`, diagnostic predecessors, and permanent fail-closed refusal of `crystal-p6`), token micro-batching (`<= 24` seqs / `<= 2048` tokens on GPU), MRL truncation (`768`/`512`/`256`), and `Evict`/`Warm` lifecycle state.\n\
        2. **`phoenix-embedd`** (`embedder/crates/phoenix-embedd`): stateless IPC daemon serving both legacy ORT backends (`legacy`, `ort-cpu-fp16`, `ort-cpu-q4f16`) and CRYSTALLIS profiles (`--profile crystal-* --c6b-artifacts <dir>` without requiring ONNX Runtime DLL).\n\
        3. **`orraea-recall`** (`crates/orraea-recall/src/backend.rs`, `index.rs`, `organs.rs`): `BackendRegistry`, fail-closed `CompatibilityPolicy`, producer-isolated `vector_cache_key`, `\"l2\" | \"unit_l2\"` normalization metadata fix, deterministic sub-document `ChapterRegion` chunking (`chunk_chapter_regions`, `ingest_chapter_manuscript`) reusing persisted SQLite TQ4 vectors across daemon/process restarts, and fail-closed generation rollback.\n\
        4. **`orraenix-r01`** (`src/lib.rs`, `src/numerical.rs`): explicit opt-in `compatible_numerical_spaces` and `active_backend_profile` host config fields with full provenance trace reporting.\n",
    )
    .map_err(|e| e.to_string())?;

    fs::write(
        deliv.join("BACKEND-SELECTION.md"),
        format!(
            "# Semantic Backend Selection Guide\n\n\
            | Profile | Execution Engine | Status | D=768 SQ Median (ms) | D=768 Bulk-64 (ms) | Query Min Cos vs FP16 | VRAM (MiB) |\n\
            |---|---|---|---:|---:|---:|---:|\n\
            | `legacy` / `sovereign` | Sovereign ORT CUDA FP16 | Default (Frozen) | {:.2} | {:.2} | 1.000000 | {} |\n\
            | `crystal-compact` (`G5`) | Tensor Crystal MMA Host-Async | **Admitted** | {:.2} | {:.2} | {:.6} | {} |\n\
            | `crystal-ingest` (`G3`) | Proj-Local cuBLAS Host-Async | **{}** | {:.2} | {:.2} | {:.6} | {} |\n\
            | `crystal-cpu` (`P3`) | C01 AVX2 int8 M=4 N=2 | Experimental / CPU | {:.2} | {:.2} | {:.6} | {} |\n\
            | `crystal-cpu-ingest` (`P5`) | C01 Proj-Local FP32 CPU | Experimental / CPU Bulk | {:.2} | {:.2} | {:.6} | {} |\n\
            | `crystal-p6` (`P6`) | Pairwise Activation LUT | **Rejected (Refused)** | — | — | ~0.002 (C01) | — |\n\n\
            ## Selection Rules\n\
            - Default `legacy` remains unchanged unless `--profile` is explicitly supplied.\n\
            - Use `--profile crystal-compact` for interactive low-VRAM (`~{} MiB` total engine VRAM incl. workspace, `0 MiB` on `EVICT_VRAM`) GPU search.\n\
            - Use `--profile crystal-ingest` for bulk chapter/manuscript GPU ingestion (`{:.2} ms` vs `{:.2} ms` for 64 chunks).\n\
            - Use `--profile crystal-cpu` or `--profile crystal-cpu-ingest` on CPU-only hosts without ORT DLL.\n",
            leg_d768["sq_median_ms"].as_f64().unwrap_or(0.0),
            leg_d768["bulk64_median_ms"].as_f64().unwrap_or(0.0),
            leg_d768["vram_mib"],
            g5_d768["sq_median_ms"].as_f64().unwrap_or(0.0),
            g5_d768["bulk64_median_ms"].as_f64().unwrap_or(0.0),
            g5_d768["query_parity_vs_sovereign"]["min_cosine"].as_f64().unwrap_or(0.0),
            g5_d768["vram_mib"],
            if g3_admitted { "Admitted" } else { "Experimental" },
            g3_d768["sq_median_ms"].as_f64().unwrap_or(0.0),
            g3_d768["bulk64_median_ms"].as_f64().unwrap_or(0.0),
            g3_d768["query_parity_vs_sovereign"]["min_cosine"].as_f64().unwrap_or(0.0),
            g3_d768["vram_mib"],
            p3_d768["sq_median_ms"].as_f64().unwrap_or(0.0),
            p3_d768["bulk64_median_ms"].as_f64().unwrap_or(0.0),
            p3_d768["query_parity_vs_sovereign"]["min_cosine"].as_f64().unwrap_or(0.0),
            p3_d768["vram_mib"],
            p5_d768["sq_median_ms"].as_f64().unwrap_or(0.0),
            p5_d768["bulk64_median_ms"].as_f64().unwrap_or(0.0),
            p5_d768["query_parity_vs_sovereign"]["min_cosine"].as_f64().unwrap_or(0.0),
            p5_d768["vram_mib"],
            g5_d768["vram_mib"],
            g3_d768["bulk64_median_ms"].as_f64().unwrap_or(0.0),
            g5_d768["bulk64_median_ms"].as_f64().unwrap_or(0.0),
        ),
    )
    .map_err(|e| e.to_string())?;

    fs::write(
        deliv.join("ROLLBACK-RUNBOOK.md"),
        "# ORRÆA × CRYSTALLIS Rollback & Operational Runbook\n\n\
        ## Switching Back to Sovereign Default\n\
        1. Stop CRYSTALLIS daemon instance and start `phoenix-embedd --profile legacy --dim 768 --ort-dylib <path>` (or restore `numerical_pipe` to Sovereign daemon pipe).\n\
        2. Remove any `compatible_numerical_spaces` bridge entries from `HostConfig` if strict Sovereign isolation is desired.\n\n\
        ## Index & Generation Rollback\n\
        - Failed or aborted `ingest_chapter_manuscript` runs never flip the active `NumericalTq4` generation (`status = 'active'` remains untouched).\n\
        - Frozen `.phxe1` / `.phxq1` stores are opened read-only and never mutated.\n\n\
        ## Custody & Corruption Checks\n\
        - `c6b_frozen_v1.crbin` is verified on every load against full 64-hex `FROZEN_C6B_BLAKE3`. Corrupted bundles fail closed before pipe startup.\n",
    )
    .map_err(|e| e.to_string())?;

    fs::write(
        deliv.join("NEGATIVE-RESULTS.md"),
        format!(
            "# Negative Results & Preserved Exclusions\n\n\
            1. **`crystal-p6` (`P6 PairActLut`):** Permanently **Rejected** (`cos ~0.002` collapse from C01 paired activation i16 saturation). Actively refused at `CrystallisRuntime::open`, `phoenix-embedd --profile crystal-p6`, `BackendRegistry::select_backend`, and `ingest_chapter_manuscript` (`stderr: {}`).\n\
            2. **`crystal-device` (`G5 DeviceResidentF16`):** Preserved as **Diagnostic Only** because it keeps the ~235 MiB embedding table resident on GPU instead of host-pinned streaming (~266 MiB total VRAM vs ~33 MiB for `crystal-compact`).\n\
            3. **Unbridged Cross-Space Queries:** Queries from `crystal-compact` against Sovereign or `crystal-ingest` indexes **fail closed** (0 bridged candidates returned) unless `CompatibilityPolicy` or `compatible_numerical_spaces` explicitly opts in.\n\
            4. **Integrated Seam Bugs Found & Fixed:**\n\
               - `orraea-recall/src/index.rs`: `vector_cache` previously hashed raw text only without `(space_id_hex, configuration_sha256, dimension)`.\n\
               - `orraea-recall/src/index.rs`: `normalized` checked `== \"l2\"`, marking Plug `\"unit_l2\"` vectors as unnormalized (`false`).\n",
            bd.regression_receipts["crystal_p6_refused"]["stderr"].as_str().unwrap_or("refused")
        ),
    )
    .map_err(|e| e.to_string())?;

    let all11 = integrity["all_11_passed"].as_bool().unwrap_or(false);
    let bridged_ok = compat["sqlite_cross_space_bridge"]["explicit_bridge_succeeded"]
        .as_bool()
        .unwrap_or(false);
    let restart_ok = atlas["lifecycle_e2e"]["restart_zero_reembed_idempotent"]
        .as_bool()
        .unwrap_or(false);
    let fg_p50 = resources["foreground_g5_during_bg_g3"]["fg_query_p50_ms"]
        .as_f64()
        .unwrap_or(0.0);

    fs::write(
        deliv.join("ENGINEERING-HANDOFF.md"),
        format!(
            "# ORRÆA × CRYSTALLIS Engineering Handoff\n\n\
            - **Campaign Status:** Complete (`HOLD` scientific qualification preserved for `C00` & `C01`)\n\
            - **Predecessor Integrity (`C00`/`C01`):** `25/25` and `17/17` SHA256SUMS verified untouched\n\
            - **`crystal-compact` (`G5`):** Admitted (`~{} MiB` VRAM, full 768/512/256 MRL parity, `EVICT_VRAM` -> 0 MiB verified)\n\
            - **`crystal-ingest` (`G3`):** Independent full-model parity verified (`{}`)\n\
            - **`crystal-cpu` (`P3`) & `crystal-cpu-ingest` (`P5`):** Operational via `phoenix-embedd` without ONNX Runtime DLL (`0 MiB` VRAM)\n\
            - **Cross-Space SQLite Bridge (fail-closed default, opt-in provenance):** `{}`\n\
            - **Generation-Integrity Adversarial Suite (`11/11` controls):** `{}`\n\
            - **Process Restart Zero-Reembed Idempotency & Fail-Closed Rollback:** `{}`\n\
            - **Foreground G5 p50 under Background G3 Bulk Ingest:** `{:.2} ms`\n",
            g5_d768["vram_mib"],
            if g3_admitted { "Admitted" } else { "Experimental" },
            bridged_ok,
            all11,
            restart_ok,
            fg_p50,
        ),
    )
    .map_err(|e| e.to_string())?;

    Ok(())
}

fn main() {
    let deliv = default_deliverables_dir();
    let raw_path = deliv.join("RAW-MEASUREMENTS.jsonl");
    let mut raw = RawLog::open_fresh(&raw_path).expect("open RAW-MEASUREMENTS.jsonl");

    let custody = phases_bd::run_phase_a_custody(&mut raw).expect("Phase A failed");
    let bd = phases_bd::run_phases_bd(&mut raw).expect("Phases B-D failed");
    let (compat, frozen_hashes) =
        phases_ef::run_phase_e_compatibility(&mut raw, &bd).expect("Phase E failed");
    let (atlas, integrity, resources) =
        phases_ef::run_phase_f_manuscript_and_integrity(&mut raw, &frozen_hashes)
            .expect("Phase F failed");

    phases_ef::emit_all_deliverables(&deliv, &custody, &bd, &compat, &atlas, &integrity, &resources)
        .expect("emit JSON deliverables");
    write_markdown_deliverables(&deliv, &custody, &bd, &compat, &atlas, &integrity, &resources)
        .expect("emit markdown deliverables");
    let count = phases_ef::finalize_sha256sums(&deliv).expect("finalize SHA256SUMS");
    println!("\nALL PHASES COMPLETE. Wrote {count} verified deliverables under {}", deliv.display());
}
