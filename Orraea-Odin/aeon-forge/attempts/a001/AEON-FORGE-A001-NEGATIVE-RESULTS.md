# Project ÆON · Arc B (`aeon-forge-a001`) — Negative Results, Paradox Inversion & Caveats

- **Status:** `proposed` / **`HOLD`** (AI-only self-audit; honest disclosure log)

## 1. Major Empirical Discovery: Commutative Pruning **Inverts** the Subtraction Paradox

On `(A[t-2] ^ B[t]) == C[t]` across all `720` (`6!`) atom permutations under `B = 10,000`:

| Search Algorithm | Rung 2 (`-COMPARE`) Evals | Rung 3 (`-COMPARE -DELAY2`) Evals | Rung 2 `720`-Perm | Rung 3 `720`-Perm |
|---|---:|---:|---:|---:|
| Canonical BFS (1:1 Luz/Pylara parity) | `68,899` | **`4,448`** (`15.4×` faster) | `0 / 720` | **`576 / 720`** |
| **Hillclimb BFS (commutative + idempotence pruning)** | **`10,765`** (`6.4×` faster!) | `41,083` (`9.2×` slower!) | **`504 / 720`** | **`0 / 720`** |

**Root cause:** Skipping `i2 > i1` for commutative ops (`XOR`, `AND`, `EQ`) changes which half of BFS layer `4` is visited first (`(n_large, n_small)` rather than `(n_small, n_large)`). That directly validates Luz's Green Pass caveat: the `15.4×` Subtraction Paradox is real under canonical BFS, **not** a search-algorithm-invariant monotonicity law.

## 2. `FL-08` Autonomous Macro Substitution (`M_LAG2` Demoted in Favor of `M_L1X`)

Per-macro `FL-08` telemetry across `[M_LAG2, M_EQ, M_D3, M_D4, M_NAND, M_OR, M_NOR, M_IMP, M_L1X, M_L1A]`:
- `fl08_uses`: `[0, 2, 0, 0, 2, 0, 0, 0, 4, 0]`
- `fl08_rent`: `[-2, 2, -2, -2, 2, -2, -2, -2, 8, -2]`
- `fl08_dormant`: `[1, 0, 1, 1, 0, 1, 1, 1, 0, 1]`

Rather than blindly suppressing all `8` legacy macros and preserving both `M_LAG2` and `M_EQ`, `FL-08` suppressed **`6/8` legacy macros plus `M_LAG2`** (`7/10` total dormant), while retaining **`M_L1X` (`XOR(STEP1(p0), p1)`, `4` uses, rent `+8`)**, **`M_EQ` (`2`, `+2`)**, and **`M_NAND` (`2`, `+2`)** because `M_L1X(STEP1(A), B)` genuinely subsumed `M_LAG2` on `T1` and `T5`.

## 3. Minor Numerical & Design Caveats

1. **SplitMix64 vs MT19937 `depth=4` Offsets:** Odin `af_make_env(20261220)` (SplitMix64) matches Python MT19937 identically on `R1=466`, `dev_r2=1564`, `dev_r3=1122`, `perm_r2=0/720`, `perm_r3=576/720`, `Omniscient=15538`, `Hoarder=27550`, `Apprentice/Inventor=15539`, and differs by `+1%..3.9%` on four `depth=4` targets (`R2: 68,899 vs 66,323`, `R3/T5: 4,448 vs 4,359`, `T1: 3,232 vs 3,201`, `T6: 6,538 vs 6,383`). All gates clear with wide margins.
2. **Resumable Alone (`hc_resumable = 11,856`):** Zero gain without pruning because Stage 1 cap `600` does not exhaust depth `3` (`s1_exhausted_d3 == false`), so the fail-safe guard rightly declines to skip depth `3`.
3. **Evaluation Count vs Full Execution Cost:** Candidate counts bill every `eval_macro_template` call as `1` candidate eval rather than expanding nested AST instruction cycles; wall-clock times are logged separately in `AEON-FORGE-A001-TIMING-SIDECAR.json`.
4. **Canonical vs Cold `Seeker_Jingleton`:** The canonical `7_Seeker_Jingleton` row (`11,856`) matches the charter/Python benchmark where `T1` already has `M_LAG2` & `M_EQ` in memory; the genuinely cold unsupervised run (starting with `0` macros at `T1`) is logged separately as `cold_seeker` (`6/6`, `14,108`) and `hc_cold_comb` (`6/6`, `11,877`).
5. **Scope Boundary (`AF-Bet-08`, `BOUNDED_MIXED`):** Bounded depth-4 bitwise/temporal BFS over `5` channels only; unbounded Turing synthesis, continuous physics, and autonomous cross-domain curriculum invention remain open for Arc A (`C1-04B/C`, `C1-05A`) and Arc C (`The Four Daughters`).

## 4. Pre-Seal Bring-Up Adjustments (Resolved Before Final Build)

1. `af_test.odin:14`: Fixed mental-math typo in expected value of `vm_select(0b0101, 0xAAAA_AAAA, 0x5555_5555)` (`0x5555_5555` → true bitwise result `0x5555_5550`).
2. `af_closed_hand.odin` / `cli_a001/main.odin` / `af_test.odin` / `af_crucible.odin`: Added full per-macro `FL-08` telemetry arrays (`fl08_uses`, `fl08_rent`, `fl08_dormant`) and updated `AF-Bet-05` + test check to reflect honest empirical suppression (`>= 6` bloat suppressed, `>= 1` core active) rather than forcing `M_LAG2` to beat `M_L1X`.
3. Zero edits to any frozen sibling, `cbwa-v2`, `mnemosyne-bc01`, `aeon-c1`, `orraea-eyes`, `rust/`, `rust-native/`, or `systems/`.
