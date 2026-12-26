# PHYSIS `a001` — Results Summary

- **Campaign / Run / Attempt:** `ginger-kitsune-odin-lab-v01` · `physis-a001` · `a001`
- **Status:** `completed` (engineering verification passed; scientific qualification **`HOLD`**, authority **`proposed`**, review **`ai_only_self_audit`**)
- **Scope Statement:** Classical exact integer and symbolic computation in standalone Odin (`core:*` only; Python 3 stdlib oracle). **No claims of physical quantum computing or faster-than-light nonlocality are made.**
- **Isolation:** Strictly standalone under `Orraea-Odin/physis/` (no other repository directory modified); build/run target `C:\orraea-odin-target\physis\` (zero writes to `G:`).

## Toolchain & Static Hygiene

- **Compiler:** Odin `dev-2026-12` (`-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`, bounds checks ON)
- **Static Scan (`src/*.odin`, `cold/*.odin`, `cli/*.odin`):** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`
- **Tests (`odin test src`):** `4/4` passed in `5.7743ms` (`0` leaks, `0` bad frees, `0` warm heap allocations across `10,000` hot-path calls under `mem.Tracking_Allocator`)

## Key Measured Results (`physis_run_raw.json`)

| Gate / Module | Check | Observed Result |
| --- | --- | --- |
| `PH-G0` | `Physis_Receipt_64` ABI & warm allocs | `64 B`, align `64`, `0` warm allocs / `10,000` ops |
| `PH-G1` | Exact $\mathbb{Z}[\zeta_8, 1/\sqrt{2}]$ identities & overflow guards | `1,000` identities PASS; `i64` wrap witness caught at $M=19484$ vs exact `i128`; `sde=62` & coeff `> SAFE_M_I128` refused |
| `PH-G1` | `1,000`-layer Clifford `(S·H)` stability | `max_sde = 1`, `max|coeff| = 1` |
| `PH-G1` | `50` random `(T_odd · H)^40` non-Clifford circuits | `50/50` exact unitarity & admissibility |
| `PH-G2` | Exhaustive swap & selective-capture bijections | `131,072/131,072` swaps; `512/512` selective captures (`mask=0b1000`) |
| `PH-G2` | Closed `8x8` BBM & HPP `32`-tick loops | `mass_viols=0`, `complete_system_rev_ok=true`, `erased_sink_lost=2` (both) |
| `PH-G3` | `8/8` MZ octants (Hadamard & $B_{\text{sym}}$) | Exact sum = `den`, `r=0 → 1`, `r=4 → 0` |
| `PH-G3` | EV sensor (blocked) | `d0=1, d1=1, abs=2, den=4` |
| `PH-G3` | Zeno `4`-cycle (open / blocked) | Open: `P0=0/1, P1=1/1`; Blocked: `P0=(17+12√2)/64, Abs=(47-12√2)/64` |
| `PH-G3` | Two-particle HOM (`dist`, `boson`, `fermion`) | Dist `2/4, 2/4`; Boson `2/2, 0/2`; Fermion `0/2, 2/2`; all reversible |
| `PH-G3` | Witness-overlap HOM dip (`γ ∈ {1, 1/√2, 0}`) | `0/2`, `2/8` (`1/4`), `2/4` (`1/2`) |
| `PH-G3` | Born `65,536`-shot MZ `r=1` | `hits0=55,993` vs `(2+√2)/4`, `|z| = 0.6024 < 3.5` |
| `PH-G3` | Born `65,536`-shot `8`-slit DFT-8 (`mask=0x03`) | `[16418, 13903, 8093, 2375, 0, 2444, 8141, 14162]`, dark bin `4 == 0`, `max |z| = 1.6912 < 3.5` |
| `PH-G4` | Exact synthesis `I0 = 3/4` (`H·T·H·T·H`) | `amp0=(1,0,1,-1)`, `sde=2`, `(3,0)/4` |
| `PH-G4` | Deduped Clifford+T BFS for `1/3` (`sde ≤ 6`) | `(41-14√2)/64 ≈ 0.331266` (`|err| ≈ 0.002068 < 0.005`) |
| `PH-G4` | Relative phase-sign flip blind spot | `(A,B)` and `(A,-B)` both pass `check_state_admissible` while flipping detector `1/1 → 0/1` |
| `PH-G4` | `200` 1-bit & `sde` corruptions | `200/200` caught |
| `PH-G5` | Decoherence, eraser & observer boundary (`EN1..EN5`) | `decoherence_all_ok = true` |
| `PH-G6` | Exhaustive `16` deterministic LHV models | `max|S| = 2` (`8` at `+2`, `8` at `-2`) |
| `PH-G6` | Bell auditor refusals & causal cone | Codes `[10, 11, 12]` (`REFUSED_COMM_LEAK`, `REFUSED_SELECTION_BIAS`, `REFUSED_SETTING_DEP`); cone `t=5 → false, t=7 → true` |
| `PH-G6` | Exact singlet CHSH & `65,536`-shot Born | Exact `S = 2√2` (`(0 + 16√2)/8`), `no_sig_ok=true`, empirical `S = 46096/16384 = 2.81348` |
| `PH-G7` | Dual-pass determinism & cold snapshot | `run1 == run2` (`9 ms` each), `608 B` snapshot verified (`sha_ok=true, chain_ok=true`), corrupt copy (`^0x55`) refused |
| `PH-G7` | Independent Python 3 stdlib oracle | `ORACLE_ALL_OK=True` (`24/24` checks, `failed=[]`) |

## Key Artifacts & Digests

- Binary: `C:\orraea-odin-target\physis\physis_a001.exe` (`456,704 B`, SHA-256 `b5aec92493267cde0b9147b68c57b5cec4e535f80760605339ea6479e5d984d8`)
- Raw output: `C:\orraea-odin-target\physis\run1\physis_run_raw.json` (byte-identical to `run2`, SHA-256 `ccff2cc211ce50304f84a4affaeeb63313cf5492320e4841d56c2157dece97b2`)
- Cold snapshot: `C:\orraea-odin-target\physis\physis_snapshot.bin` (`608 B`, SHA-256 `c2a26fb599dd3c9ea8d665d6d01e0e720b77ab9cbbd40422de04a8d22a5edbc2`, payload SHA-256 `b848689a63428af2f49b2f34ff7ba00f855364111165d1e83d340219223f0db6`, `final_origin_root=0x02067dfd62fdc2c1`)
- Oracle verification: `C:\orraea-odin-target\physis\oracle_verify.json` (`all_ok=true`)
