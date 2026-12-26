# `SYMBIOGENESIS-a001` — Inspection and Cleanup Receipt

## 1. What Was Inspected

- **External manuscript:** *Neural Network of Transformers* (Hamdi & Sasano, 2026-12-24, `alphaXiv:2612.nnt`) via user-supplied abstract, AI overview (`p1–p26`), and transcript. Full PDF/LaTeX equations and code were not available.
- **Repository donors (`C:\code land\clean-rust\Orraea-Odin\`):** `credit/src`, `axon_tile/src`, `act/src`, `crossbar/src`, `attention/src`, `qst/`, `qst-v3/`, `kintsugi/`, `jester-echo/`, `catbox/`, `homeostasis/`, `cap-frozen/`, `synaptogenesis-frozen/`. Confirmed `neurogenesis`, `vernalis`, and `morphogeometria` are absent from `Orraea-Odin/`.
- **Executed source code:** All files in `symbiogenesis/src/`, `cli/main.odin`, `python_ref/symbio_ref.py`, `oracles/verify_sym.py`, and `build.ps1`.
- **Frozen predecessors:** Confirmed zero modifications to `cap-frozen/` (`080-cap-frozen`) and `synaptogenesis-frozen/` (`081-synaptogenesis-frozen`).

## 2. Defects Discovered & Repaired

1. **Dead local binding (`sym_cell.odin`):** `w0 := (src_s0 & ib) != 0; _ = w0` removed before principal execution.
2. **Incomplete 4-regular `RANDOM` pairing (`sym_graph.odin`):** At `N=16`, greedy random pairing terminated with `31` edges instead of `32` (failing degree-match vs `EXPANDER`). Repaired with bounded cycle restarts verifying exact degree `target_deg` for every node across `N ∈ {4, 8, 16, 32, 64}`.
3. **Unconnected-pin bias on `no_comm` controls (`sym_cell.odin`, `sym_habitats.odin`):** `MONOLITHIC` and `INDEPENDENT` previously wasted 10/16 wire-selector values on permanently disconnected message pins `4..13`, stalling `parity` discovery at `err = 31`. Restricted `no_comm` selector initialization/mutation to physically connected local wires `0..3` and added bounded random-restart escape (`stale >= 120`) inside the same search budget. Verified genuine learned `parity (len 2..9 → len 64)` = **`64/64` exact**.
4. **CRITICAL — `MONOLITHIC` length-1 confounder on spatial habitats (`sym_habitats.odin`, `sym_experiments.odin`):** First full sweep set `eff_n = 1` for `MONOLITHIC` on `H3_REVERSAL`, `H4_BOUNDED_SORT`, and `H5_COMP_BOOLEAN`, turning spatial tasks into trivial length-`1` problems (`100.00%`). Repaired `MONOLITHIC` to stream the **exact same length `L = 8`** sequence sequentially through cell `0`, added oracle check `monolithic_matched_spatial_length`, and **reran the entire build, test suite, sweep, determinism check, and Python oracle**. Post-fix `MONOLITHIC`: `H3 = 53.56% / 1.95%`, `H4 = 81.05% / 22.27%`, `H5 = 82.86% / 10.55%`.
5. **Suboptimal `EXPANDER` stride at `N=64` (`sym_graph.odin`):** Python reference revealed stride `11` gave diameter `7` (worse than `RANDOM` `5`). Updated to stride `19` giving diameter `6` (matching `HYPERCUBE` `6`, vs `RING` `32` and `GRID` `8`).

## 3. What Was Consolidated / Removed

- Kept Phase I strictly clean with **one live donor import (`credit/src.crd_clamp`)** and zero kitchen-sink unused donor calls.
- Kept `ORACLE_CEILING` completely separated behind `is_oracle` and labelled explicitly as NOT a learner.
- Stripped non-deterministic `elapsed_ms_non_det` from output JSON for bitwise dual-pass determinism (`run1 == run2`).

## 4. Verification Rerun After Final Edits

- `STATIC_SCAN`: `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`
- `odin test src` (bounds ON, strict `-vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`): **`4/4` in `3.5684ms`** (`0` leaks, `0` bad frees, `0` warm allocs across `2,000` `64`-cell ticks)
- Principal sweep (`140` configs, `8` paired seeds, `17.544 s` native runtime): `run1 == run2` SHA-256 `6f0f23fe7aba3f3d52adce2e44e0c630fda75043866168312abd6bc09e4f18f2`, `FINAL_RECEIPT_ROOT=0xfc8811e3d871ed06`
- Independent Python 3 oracle: **`SYM_ORACLE_OK=True`**, `11/11` checks passed, `failed=[]`

## 5. Unresolved Items (Explicitly Open)

- **`H4_BOUNDED_SORT` positional-prior shortcut:** `DIFF` controls (`INDEPENDENT` `83.74% / 24.61%`) exploit marginal `P(pop(x) > i)` per cell position; under `p=0.75` shift exact acc drops to `14.06%`.
- **`ASYNC` sweep-direction confound:** `ASYNC` (`i=0..7`) jumped `H4_BOUNDED_SORT` `+15.53 pp` bit / `5.0×` exact on `GRID`, likely partly aligned with left-shift sort direction; reverse-order/random-order `ASYNC` was not yet tested.
- **Unmatched state bytes for `MONOLITHIC` (`1 B` vs `2 B` for `N=8`):** Reported explicitly in every table/JSON row (`state_bytes`).
- **Low evolutionary convergence on `H1_DELAYED_PARITY` / `H2_BINARY_ADD` for `N=8` communicating cells:** Black-box `(1+1)` mutation over `64 B` (`8 × 8 B`) under `600–800` evals leaves substantial headroom compared to `MONOLITHIC` (`8 B`).
- **Stop boundary respected:** Regenerative hidden memory (`CAP`, `QST3`, `KINTSUGI`) is **NOT** integrated yet; remains Phase II/III future work.
