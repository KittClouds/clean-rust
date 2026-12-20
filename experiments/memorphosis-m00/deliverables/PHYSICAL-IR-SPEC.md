# PHYSICAL IR SPECIFICATION · MEMORPHOSIS M00

Defined natively in `crates/memorphosis-core/src/physical_ir.rs`.

## 1. Residency Tiers (`ResidencyTier`)
1. `GpuRegistersOrShared`: transient activations, `xs[4][128]` warp-broadcast blocks, `FWHT-1024` SMEM butterflies.
2. `GpuVramResident`: rolling `S` (`150.99 MB`) + `conv_state` (`5.90 MB`) + `F32` norms/SSM parameters + active suffix FP16 KV cache.
3. `GpuVramCoalescedRepacked`: K-major `1.75 bpw` SoA ternary weights `[nb, 7, n_rows]` (`5.07 GiB` trunk + `0.26 GiB` LM head, ZERO byte expansion over raw GGUF `PTQ1_0`).
4. `CpuL3CacheEligible`: warm host `TileKV` prefix tiles (`<= 72 MiB`) when context spills VRAM but fits 96 MiB 3D V-Cache.
5. `CpuPinnedHostRam`: `token_embd.weight` (`265 MiB` read-only `PTQ1_0` host lookup @ ~3.8 us/tok saving 265 MiB VRAM), plus RAM session checkpoints (`HostSessionSnapshot`).
6. `NvmeFileStore`: cold GGUF weight backing (`6.23 GB`).

## 2. Mutation Rules (`MutationRule`)
- `Immutable`: quantized trunk, `output.weight`, `token_embd`, Hadamard signs.
- `AppendOnlyPrefix`: full-attention KV cache up to committed cursor `pos` (truncates cleanly on speculative rollback).
- `TransactionalStagedCommit`: DeltaNet `S` + Conv `conv_state` snapshots (`snapshot_to_stage` / `restore_from_stage` via GPU D2D staging).
- `EphemeralScratch`: single-step buffers (`hidden`, `qkv_cur`, `ffn_gate/up/swiglu`) & draft KV (`blk.64` NextN).

## 3. Plan Synthesizer (`synthesize_execution_plan`)
Takes `(MachineAtlas, HardwareTarget, WorkloadProfile)` -> chooses `LifecyclePolicy`, `host_pin_token_embd`, `gpu_kv_cells`, `cpu_prefix_kv_cells`, `pcie_vmm_cells`, and predicts `predicted_step_ms` + `predicted_committed_tok_s`.
