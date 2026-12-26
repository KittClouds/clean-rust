# `QUANTSUGI-A001` (`Q-KINTSUGI`) — `32 × 32 × 16`-Lane Quantum-State Kintsugi

- **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` · `quantsugi-a001`
- **Classification:** `quant-inspired` (100% deterministic classical exact integer arithmetic over Gaussian integers `Z[i]` and `GF(16)`; zero floats, zero quantum-hardware or quantum-speedup claims)
- **Authority / Scientific Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`
- **Live Read-Only Donors (zero edits):** `qst/src` (`phase_kick_zi`, `grover_diffuse_zi`, `grover_diffuse_mean_zi`, `gcd2_shrink_zi`, `norm_and_peak_zi`, `max_abs_amp_zi`, `seal`), `kintsugi/src` (head-to-head benchmark + `BOWL6`), `kintsugi-fano/src` (head-to-head benchmark)

## Architecture (`32 × 32` Canonical Grid · `1,024` Cells · `16` `Z[i]` Lanes)

1. **Engine A · Interferometric Morphogenetic Sheet ([qk_morph.odin](src/qk_morph.odin)):**
   - Stores a `128 B` (`#align(64)`, 2 cache lines) exact Gaussian-integer wavefunction `Q_Wave_128` (`[16]i32` `re, im`, widened losslessly to `qst.Lanes` `[16]i64`) per cell (`128 KiB` full-sheet L2-resident footprint).
   - Replaces classic `kintsugi`'s premature `EMPTY (0)` collapse with exact superposed neighbor-union propagation (`U_d = UNION_{s in supp(nbr_d)} seen[w][d][s]`), unitary quarter-turn phase kicks on surviving subspaces (`qst.phase_kick_zi`), live `qst` Grover amplification on singleton collapse (`peak = 3721/4096 = 90.8% >= 75%` in 2 beats), Cryostasis thaw on contradicted cells, and bit-exact Cryostasis skipping on calm cells.
   - Supports multi-blueprint Schrödinger superpositions (`1..8` overlapping `32 × 32` worlds) that hold exact superposed state without hallucination (`OPEN_SUPERPOSED`) until a distant cue cell collapses the sheet (`WHOLE_CRYSTAL`).

2. **Engine B · Phase-Tagged Cauchy `GF(16)` `[7, 3, 5]` MDS Fano Canvas ([qk_gf16.odin](src/qk_gf16.odin), [qk_fano.odin](src/qk_fano.odin)):**
   - Keeps the exact `32 × 32` torus, exact `8 B`/cell (`7` bytes + `gone` bitmask), and exact distant `SEAT[0..6]` partner layout (`>= 10` cells apart) of `kintsugi-fano`.
   - Upgrades binary `GF(2)` `[7, 3, 4]` XOR lines to a systematic Cauchy `[7, 3, 5]` MDS code over `GF(16)` (`x^4 + x + 1`, `a = {0,1,2}`, `b = {4,5,6,7}`): minimum distance `d = 5`, `35 / 35` invertible triads (`0` collinear failures), and 4 strictly distinct nonzero entries in every row of `H` (eliminating identical-delta syndrome cancellation).
   - Couples certified MDS consensus (`agree >= 5` on mend, unique `4`-member coalition confirmation on doubt) with live `qst` `Z[i]` Grover verification and syndrome Cryostasis skipping (`0` triad/WHT work on clean families).

## Build & Verification

```powershell
powershell -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\quantsugi-a001\build_and_run.ps1"
```

Outputs build artifacts and canonical JSON receipts to `C:\orraea-odin-target\quantsugi-a001\` (zero writes to `G:`).
See [RESULTS.md](RESULTS.md), [NEGATIVE-RESULTS.md](NEGATIVE-RESULTS.md), and [INSPECTION-AND-CLEANUP.md](INSPECTION-AND-CLEANUP.md).
