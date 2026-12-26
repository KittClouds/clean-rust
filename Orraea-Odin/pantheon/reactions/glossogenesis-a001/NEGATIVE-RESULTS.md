# `GLOSSOGENESIS-a001` — Negative Results & Scientific Boundaries

Preserved honestly per `AGENTS.md`. Do **not** hide or soften these outcomes.

## NR-1 · Monotonic Superset `L_2_Full` Lost `5 / 5` to Exhaustive `L_0` Depth 3

When `L_2` kept its base vocabulary (`L_2_Full = L_0 ∪ L_2_Comp`, `271,196` candidates), **`L_0` raw depth 3 won every single blind transfer arena (`T0..T4`)** with `0 / 4` `COMP_ONLY` selections and `0 / 4` 3-SE wins over `L_0` or `L_Rand_Full`:

- `T1`: `L0* = ((b^2)^(b-(b^2)))` (`370,815`) vs `L2c* = 298,652`
- `T2`: `L0* = min((s+b),(a-2))` (`345,489`) vs `L2c* = 336,541`
- `T3`: `L0* = (16+(s-(b^64)))` (`235,475`) vs `L2c* = 224,645`
- `T4`: `L0* = max(a,(32^(b-2)))` (`138,170`) vs `L2c* = 67,351`

**Interpretation:** For 2–4 action decision laws over `i8`, exhaustive `L_0` depth 3 (`238,627` programs) already synthesizes sharp bitwise sign-flip and phase-threshold laws (`b^64`, `32^(b-2)`, `(b^2)^(b-(b^2))`). Expanding the language created `7,824` genuinely new semantics outside `L_0` depth 3 and biased the `~32k` compositional slice above `L0_Deep_Flat` (`3/4`) and `L_Rand_Macro` (`2/4`), but **did not unlock higher-scoring transfer laws than exhaustive `L_0` depth 3 in these four habitats**.

## NR-2 · Algebraic Self-Cancellation Caught on `T2_PoisonDecoy_A_D_G`

`L_2c` selected `(F1(s,a)^32)` which unrolls to `((32^(2+min(s,a)))^32)`. Because `x ^ 32 ^ 32 == x`, the macro **collapsed straight back to the 2-op raw `L_0` law `2+min(s,a)`** — losing to `L0_Flat3`, `L0_Deep_Flat`, and tying `L_Rand_Macro` (`336,541`). Our exact 512-point horizon oracle correctly classified it as **`IN_L0_DEPTH3`**, confirming the anti-macro-hiding check works.

## NR-3 · `T4` Compositional Slice Lost to Random-Macro Control

On `T4_CompoundArbiter_K_P_Q`, `L2c` (`67,351`) beat `L0_Deep_Flat` (`66,544`, 3-SE) but **lost sharply to `L_Rand_Macro` (`85,586`, `>RandM=false`)**. Compositional bias is not universally dominant over random macros of matching arity/count.

## NR-4 · Unrolled AST Op Count Overstates Minimal DAG/Canonical Size

`gg_unroll_program` reports **tree-unrolled** primitive counts (`expanded_prims`), which double-counts shared sub-expressions:
- `T1`: `F2((b^2),(b^2),s)` reports `9` raw ops, but `max(x,x) == x`, simplifying semantically to `min(s,0) + (b^2) + 2` (`4` unique ops).
- `T3`: `(F0(F1(8,b),s,8)-F1(8,b))` reports `7` raw ops, evaluating `F1(8,b)` twice.
- `T4`: `(F2(F2(b,1,1),b,4)+F2(b,1,1))` reports `9` raw ops, evaluating `F2(b,1,1)` twice.

Horizon classification (`OUTSIDE_L0_DEPTH3`) uses the exact **512-point semantic fingerprint** rather than AST size, so it is unaffected by redundant AST trees; however, `expanded_prims` should not be conflated with minimal circuit complexity.

## NR-5 · Marginal `C1` Promotion Threshold (`+0.29%` Raw Margin)

In `Stage 1`, `C1_Janus_x_Glasswing` promoted `F2 = F0(s,a,b) + 2` (`L1 = 76,035` vs `L0 = 75,815`, `+220` raw score = `+0.29%`) using the rule `r_l1.final_score >= r_l0.final_score` (both `DEFEATED` vs `R0`), **without** requiring a paired 3-SE win of `L_1` over `L_0`. A stricter promotion gate (`L1 > L0` by 3 SE) would reject `F2` unless tested on deeper/harder Chemist habitats where `L_0` depth 3 actually hits a ceiling.

## NR-6 · `A1` and `A3` Founding Arenas Did Not Promote & `Stage 3` Lesions Apply to `L_2c` Only

- `A1_WalshVeil_x_CAP` tied `R0` (`134,696 == 134,696`, `NOT_CONFIRMED`).
- `A3_Axon_x_Dendrite` fell short of `R0` (`232,343 < 240,662`, `UNDEFEATED`).
- `Stage 3` Leave-One-Faculty-Out lesions measure drops inside the `L_2c` compositional slice (`+31,143 / +32,061 / +17,155`); inside `L_2_Full` (where `L_0` won `4/4`), lesioning `F0/F1/F2` would yield `0` delta.
- Qualification remains **`HOLD`** (`proposed`, `ai_only_self_audit`). No creature integration is authorized.
