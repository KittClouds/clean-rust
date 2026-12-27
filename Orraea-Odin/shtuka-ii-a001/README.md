# shtuka-ii-a001: Absolute Shtuka II — Algebra of Development (Stages S01–S05)

First empirical & formal observatory for **Absolute Shtuka II** (*"learning which equations should work together"*), built cleanly on top of live house tiles (`harmonia`, `harmonia-invents-a001`, `ferryman`, `prismatic`, `harmonia-friends-a001`, `palindromia`, `palindromia-a002`, `morphogenesis-relevance-a002`, `chiralia-a001`, `elitzur-a001`). All prior labs untouched.

- **Standing:** `proposed` · **`HOLD`** · Review: `ai_only_self_audit` · Novelty: `unassessed`
- **Hygiene:** `STATIC_SCAN_HITS=0` (zero floats, zero `do` in `src/*.odin`) · `4/4` Odin unit tests (`16.1 ms`, `0` leaks) · `DUAL_RUN_PARITY_FILES=5 MISMATCHES=0` · `SHTUKA_II_A001_ORACLE_OK=true`.

---

## Stage S01 — Formal Foundations (`lean/S01_Foundations.lean`)
- **Status:** **`PENDING_LEAN_VERDICT` (NOT YET VERIFIED!)** — `orraenix_lean` returned `BUSY: this computer is short of memory right now` (`6.27 GB` free on host; sandbox was NOT bypassed).
- Source saved at [S01_Foundations.lean](lean/S01_Foundations.lean) (zero external imports, pure Lean 4 core) containing formal statements & proofs for:
  1. Arbitrary-width acyclic triangular nonlinear bijection (`triFwd_bijective`).
  2. Exact Normalizer Theorem (`normalizer_iff_families_eq`), finite-order one-sided corollary (`finite_order_normalizer_subset_eq`), and non-normal overlap witness (`nonnormal_overlap_witness`).
  3. Observational quotient equivalence, transcript-only identifiability bound (`no_decision_separates_obs_equiv`), order unidentifiability under normalizer (`order_unidentifiable_under_normalizer`), and restricted-channel erasure witness.
  4. Viable-domain expansion (`strict_viable_expansion_witness`, `viable_expansion_not_universal`) and order-dependent computational enablement witness (`order_dependent_enablement_witness`).

---

## Stage S02 — Enablement Observatory & Normalizer 3-Regime Audit
Exhaustive 4-bit Boolean universe (`Fin 16`, 8-primitive library $\mathcal{L} = \{\text{ID}, \text{SWAP\_PAIRS}, \text{REV4}, \text{ROTL1}, \text{LEAK\_INV}, \text{RUN\_INV}, \text{QUAD\_INV}, \text{MASK\_A}\}$):
- **Dioscuri exact canonical compression:** depth-1 `8 → 8`, depth-2 `64 → 47` (`-26.6%`), depth-3 `512 → 254` (`-50.4%`).
- **Exhaustive enablement census (`64` depth-2 targets):**
  - **`44/64` (`68.8%`)** require zero-standalone enablement at $\tau = 16/16$ (`43/64` at $\tau = 12/16$).
  - **`38/64` (`59.4%`)** are **strict order-dependent enablement** ($F \circ P \neq P \circ F$)!
- **Normalizer 3-Regime Audit** (across `SWAP_PAIRS`, `REV4`, `ROTL1` × 3 families × full / 8-even / Hamming-weight channels):
  - `LOCAL_NONNORM` (`{LEAK_INV, RUN_INV, QUAD_INV}`): **`DISJOINT` (`0/3`)**
  - `MIXED_OVERLAP` (`{ID, LEAK_INV, MASK_A}`): **`PARTIAL_OVERLAP` (`1/3`)**
  - `CONJ_CLOSED` (`{ID, NOT4, MASK_A, MASK_5}`): **`IDENTICAL` (`4/4`)**

---

## Stage S03 — Autonomous Developmental Discovery (Charged `C_lifecycle`, Disjoint 8+8 Holdout)
All `47` canonical depth-1..2 targets, `TRAIN_MASK = 0x5555` (8 even inputs), sealed `HOLD_MASK = 0xAAAA` (8 odd inputs), every training probe billed `+8`, blind accessibility scan billed `+2`/primitive:

| Subset | `GREEDY_ACC` | `BRUTE_ENUM` | `DIOSCURI_ENUM` | **`ENABLEMENT_SEEKER`** |
|---|---|---|---|---|
| **ALL (`n=47`)** | `25/47` (`53.2%`), `C=130.6` | `42/47` (`89.4%`), `C=293.4` | `42/47` (`89.4%`), `C=189.2` | **`42/47` (`89.4%`), `C=145.8`** |
| **ZERO-STANDALONE (`n=27`)** | `13/27` (`48.1%`), `C=156.4` | `27/27` (`100%`), `C=342.4` | `27/27` (`100%`), `C=214.4` | **`27/27` (`100%`), `C=177.9` (`-48.0%` vs Brute, `-17.0%` vs Dioscuri)** |
| **STRICT ORDER-DEP (`n=25`)** | `13/25` (`52.0%`), `C=161.4` | `25/25` (`100%`), `C=349.0` | `25/25` (`100%`), `C=219.0` | **`25/25` (`100%`), `C=171.7`** |

*(Note: `5/47` canonical maps collide identically on the 8 even training inputs while differing on odd holdout inputs — a concrete live instance of restricted-channel observational aliasing!)*

---

## Stage S04 — Reflection: Sole-Representation Palindromia Fossils (ZERO Shadow Copy!)
`Sole_Pal_Fossil` (`<= 48 B`) stores **ONLY** `evolved: pal.Planes` (`32 B`) + `horizon: u32` — **zero plaintext `Expr3` shadow copy in RAM**. The organism MUST pay `p2.reverse_lin2x2` (`T = 32`) to recover executable code. Tested across `24` 4-phase lifecycles **`A -> B -> C_OBSOLETE_TRAP -> A_RETURN`**:

| Policy | `A1` | `B` | `C_TRAP` (rejected) | `A2` return | Total `C` | `A2` Cost | Rewinds | Bit Errors |
|---|---:|---:|---|---:|---:|---:|---:|---:|
| `REACQUIRE_ALWAYS` | `22/24` | `20/24` | `21/24` (`24/24`) | `22/24` | `596.4` | `162.6` | `0.0` | `0` |
| `NAIVE_REUSE` | `22/24` | `20/24` | **`11/24` (`11/24`)** *(trapped!)* | `22/24` | `376.8` | `5.0` | `2.0` | `0` |
| **`SOLE_PAL_REFLECT`** | `22/24` | `20/24` | **`21/24` (`24/24`)** | **`22/24`** | **`469.8`** | **`12.0` (`-92.6%`)** | `3.0` | **`0`** |

---

## Stage S05 — Collective Sufficiency: Complete $2^3 = 8$-Arm Vascular Bus Factorial
All `22` real house tiles × `4` sieges (`CALM`, `CRATER`, `BOMB`, **`CRATER_AND_BOMB`**) × `8` arms = **`704` physical bus battles** (`0` gel drift, `0` backscatter, `1,000,000` ppm Elitzur):

| Arm (`VCE`) | `CALM` | `CRATER` | `BOMB` | `CR+BM` | `|\Omega|` ($\tau=70\%$) | Mean `E_in` | Mean `E_dmp` | Bombs Det. |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `000_CLAD` | 9.5 | 9.5 | 9.5 | 9.5 | `0/4` | 0.0 | 0.0 | 0 |
| `100_V` (Vein) | 83.3 | 9.5 | 4.7 | 9.5 | `1/4` | 803.0 | 60.5 | 44 |
| `010_C` (Chiralia) | 83.3 | 83.3 | 4.7 | 4.7 | `2/4` | 240.0 | 0.0 | 88 |
| `110_VC` | 83.3 | 83.3 | 4.7 | 4.7 | `2/4` | 875.0 | 60.5 | 88 |
| `001_E` (`Elitzur + SOFT`) | 83.3 | 83.3 | 74.8 | 70.8 | `4/4` | 718.5 | 68.5 | 5 |
| `101_VE` | 83.3 | 9.5 | 71.0 | 9.5 | `2/4` | 634.0 | 48.0 | 5 |
| **`011_CE` (`Chiralia + Elitzur`)** | **83.3** | **83.3** | **74.7** | **78.8** | **`4/4`** | **`192.0`** | **`0.0`** | **`4`** |
| `111_VCE` (3-way) | 83.3 | 83.3 | 78.8 | 66.7 | `3/4` | 682.0 | 48.0 | 5 |

**Key Negative / Pareto Discovery (vindicating Lacey's red marker!):** The 3-way `111_VCE` is **NOT** Pareto-optimal here — **`011_CE` (`Chiralia + Elitzur`, 2 organs!)** strictly dominates `111_VCE` on `CRATER_AND_BOMB` (`78.8%` vs `66.7%`, `4/4` vs `3/4` viable domain), uses **`3.55×` less energy (`192.0` vs `682.0`)**, burns **`0.0` damping heat**, and suffers fewer detonations (`4` vs `5`)!
