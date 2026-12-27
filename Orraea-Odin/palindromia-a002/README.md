# Palindromia-A002 — Palindromia V2 & V3 Spacetime Suite

**Campaign:** `palindromia-v2v3-v01`  
**Attempt:** `palindromia-a002`  
**Status:** `proposed` · `HOLD` · `ai_only_self_audit` (exploratory engineering, not promoted or independently reviewed)  
**Predecessor (frozen, read-only import):** [Orraea-Odin/palindromia/src](file:///C:/code%20land/clean-rust/Orraea-Odin/palindromia/src) — 6/6 files untouched, verified by exact SHA-256 custody check in every verification run.

## Overview

`palindromia-a002` builds **Palindromia V2** (cryptographic origin sealing, mid-flight spacetime fault surgery, light-cone factorized retrodiction, and a compact $\mathbb{F}_2$-linear bijective BCH codec) and **Palindromia V3** (native `32×32` 1,024-cell bit-parallel Margolus engine aligned 1:1 with `QUANTSUGI-A003`/`LIQUITSUGI-A003`, true sparse-block counterfactual light-cone patching, rolling 128-tick checkpointed self-healing, and a 4-gate 12-rail self-healing reversible BBM logic computer) directly on top of frozen V1 without modifying a single byte of V1 or relaxing any Margolus bijection / conservation law.

All `src/*.odin` modules satisfy:
- **0 floating-point types/ops** (`float_hits = 0`)
- **0 `do` statements** (`do_hits = 0`)
- **0 heap allocations** (`alloc_hits = 0`, purely stack / value-type bitplane arithmetic)
- **Byte-for-byte deterministic replay** across independent runs

## Source Modules (`src/`)

| File | Tier | Role | Key ABI / Constant |
| --- | --- | --- | --- |
| [p2_keyed_vault.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/palindromia-a002/src/p2_keyed_vault.odin) | V2 | Keyed bijective Margolus physics (`FEISTEL2X2_KEYED`) + authenticated `8×8` origin vault (`32`-bit payload + `32`-bit keyed Feistel MAC) | `Key256` (`32 B`), `4.29B` messages, zero codebook |
| [p2_spacetime_surgery.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/palindromia-a002/src/p2_spacetime_surgery.odin) | V2 | `6 B/tick` row/col/diag folded breadcrumbs + reverse spacetime surgery for 1-bit & simultaneous 2-bit mid-flight cosmic rays | `Breadcrumb6` (`6 B`), Pass-1 then Pass-2 collapse |
| [p2_lightcone_retrodict.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/palindromia-a002/src/p2_lightcone_retrodict.odin) | V2 | Exact backward light-cone connected-component factorization + DP mass convolution | `MAX_ERASED_V2 = 64`, `MAX_CONE_EXACT = 14` |
| [p2_linear_bijection.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/palindromia-a002/src/p2_linear_bijection.odin) | V2 | Strictly $\mathbb{F}_2$-linear bijective Margolus rule (`LIN2X2`: 4 XORs fwd/rev) + evolved `[256, 14]` Extended-BCH generator basis | `Lin_Basis14` (`448 B`, `919×` < V1 `402 KiB`) |
| [p3_grid32.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/palindromia-a002/src/p3_grid32.odin) | V3 | Native `32×32` (`1,024`-cell) bit-parallel Margolus engine (6 rules + keyed + independent scalar oracle + `12 B/tick` 32×32 surgery + rolling checkpoints) | `Planes32 :: [4][4]u64` (`128 B`), `Breadcrumb12_32` (`12 B`) |
| [p3_lightcone_patch.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/palindromia-a002/src/p3_lightcone_patch.odin) | V3 | True sparse-block counterfactual past-editing using exact backward dependency envelopes `dep[0..steps]` (zero full-grid calls) | `step32_sparse_blocks` |
| [p3_self_healing_bbm.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/palindromia-a002/src/p3_self_healing_bbm.odin) | V3 | 4-gate 12-rail parallel reversible `BBM` computer on `32×32` self-healed from an `84 B` breadcrumb trace + fixed 8-cell input port geometry | `BBM_QUAD_TICKS = 6`, `84 B` trace |

## Verification Harness & Reproduction

- Unit tests (`8/8` tests): [tests/p2_test.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/palindromia-a002/tests/p2_test.odin)
- 7-crucible confirmation CLI: [cli/main.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/palindromia-a002/cli/main.odin)
- Independent Python oracle (source hygiene, frozen V1 custody hashes, independent `LIN2X2` algebraic/Frobenius period checks, dual-run SHA-256, quantitative assertions): [oracles/check_pal_a002.py](file:///C:/code%20land/clean-rust/Orraea-Odin/palindromia-a002/oracles/check_pal_a002.py)
- End-to-end build & verification script (build artifacts written exclusively to `C:\orraea-odin-target\palindromia-a002\`): [build-palindromia-a002.ps1](file:///C:/code%20land/clean-rust/Orraea-Odin/palindromia-a002/build-palindromia-a002.ps1)

```powershell
& "C:\code land\clean-rust\Orraea-Odin\palindromia-a002\build-palindromia-a002.ps1"
```

## Companion Reports

- [RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/palindromia-a002/RESULTS.md) — exact V1 vs V2 vs V3 quantitative scoreboard, ABI footprints, and dual-run SHA-256 receipt
- [NEGATIVE-RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/palindromia-a002/NEGATIVE-RESULTS.md) — algebraic ceilings, negative boundaries, and failure modes observed during testing
- [INSPECTION-AND-CLEANUP.md](file:///C:/code%20land/clean-rust/Orraea-Odin/palindromia-a002/INSPECTION-AND-CLEANUP.md) — mandatory preflight audit, post-implementation adversarial inspection, repairs, and open boundaries
