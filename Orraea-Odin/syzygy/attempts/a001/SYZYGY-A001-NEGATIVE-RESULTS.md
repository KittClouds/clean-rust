# Project SYZYGY `a001` — Honest Negative Results & Boundaries

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` / `syzygy-a001`
- **Authority / Qualification:** `proposed` / `HOLD`

## 1. Scope Boundary (`SYZ-Bet-08`: `BOUNDED_MIXED`)
- Online discovery covers bounded finite-channel Boolean and lagged rule families (`R1` 2-var XOR, `R2` lagged XOR `lag in {2,3}`, `R3` 3-var XOR, `R4` 2-var AND over `16` channels). Arbitrary Turing program synthesis and continuous embeddings remain out of scope.

## 2. Pigeonhole False-Lock & Capacity Failure Controls
- **`10_SYZYGY_FirstMatch`** (buggy control without Unique-VS): locked prematurely onto ambiguous triples (`560 > 2^8`), dropping Joint-4 to **`1270/2880`** (`44.10%`). Unique-VS blocked **`2075`** premature locks, lifting Joint-4 to **`2412/2880`** (`83.75%`).
- **`FlatPe_NoProbeShield`** (unshielded flat `16`-slot `P_e`): suffered `-13.58 pp` Joint-4 drop under the `t = 32..51` noise storm (`2021/2880`).
- **Bring-up fixes:** Fixed compile-time `u64` constant wrap multiplication on `20000 * 0x9E37...` and replaced `fmt.sbprintf` brace literals in `syz1_g3_halting` with `strings.write_string` (caught by receipt inspection).
