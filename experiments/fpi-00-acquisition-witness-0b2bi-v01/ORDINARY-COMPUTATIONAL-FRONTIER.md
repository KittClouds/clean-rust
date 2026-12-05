# Ordinary Computational Frontier & Preflight Reference Instruments (`E2-OP`)

- **Campaign:** `fpi-00-acquisition-witness-0b2bi-v01` (`FPI-00-0B2B-I-INSTRUMENT-V01`)
- **Preflight Status:** Executed **only non-learned deterministic reference instruments & algebra controls** on `DEV_PREFLIGHT_0B2B` (`120` worlds = `10` feasible cells x `12`, `1,920` disjoint queries). **Zero learned-model training occurred.**

---

## 1. Future Complete Comparison Roster (`13`-Comparator Hierarchy)

| Class | Comparator | Algebraic / Inductive Fit | Expected `DEV_PREFLIGHT_0B2B` / Diagnostic Behavior |
|---|---|---|---|
| **Prior / Lookup** | 1. `NoSupportPrior` | Zero-shot marginal split prior | `0.3354` uniform (up to **`0.4184–0.4298`** on unbalanced `27`-rule subsets!) |
| | 2. `ExactEpisodicLookup` | Exact support dictionary `(x_s -> y_s)` only | **`0.33542`** forced acc, `1.09861` NLL (`0%` coverage on disjoint queries) |
| **Exact Symbolic** | 3. `ExactHypBank_GF3` | Exhaustive `243`-rule posterior marginalization | **`1.00000`** identifiable acc (`0.00000` NLL, `48.07%` coverage), **`0.32397`** (`1.09861` NLL) on unresolved |
| | 4. `RetainedConstraintSolver` | Exact `(x_s, y_s)` constraint retention + intersection | Identical to #3 on uniform prior |
| | 5. `IncrementalGF3_Gauss` | `GF(3)` Gauss-Jordan RREF + nullspace (`O(k * 25)` steps) | **`1,920 / 1,920`** bit-exact match with #3 (`0.64896` overall forced acc, `0.57048` NLL) |
| **Online Linear** | 6a. `NaiveRealLinear_LMS` | Real-valued ridge/LMS on raw `[x0,x1,x2,x3,1]` *(misspecified basis)* | Collapses near chance **`0.36250`** forced acc, **`1.16040` NLL** (`0.33369` on identifiable!) |
| *(Mismatch Guard)* | 6b. `AlgebraMatchedOnlineLinear` *(future)* | Multinomial logistic SGD over ternary interaction / parity-coset basis | Future algebra-matched ordinary baseline (`GF(3)` modular basis) |
| **Fixed Neural** | 7. `R0_Plain_GRU` (`W64`) | Plain GRU recurrence (`35,619` params, `64` state floats) | Tests plain fixed-weight in-context tracking |
| | 8. `R1_Addressable_Fixed_GRU` (`W64`) | Addressable 8-slot GRU (`35,619` params, `512` slot floats) | Tests slot-memory fixed recurrence |
| | 9–10. `CTM_Base_T1` & `CTM_Base_T4` (`W64`) | Recurrence without `M` or `P` (`41,931` params) | Tests internal ticking depth `T=1` vs `T=4` |
| | 11. `CMM_MDisabled_T4` (`W64`) | Unified backbone minus `M` & `P` (`43,387` params) | Backbone control without memory |
| | 12. `CMM_Ctrl_T4` & `CMM_MatchedFixedP_T4` | Retained memory `M` (`96`) + `0` / static fixed `P` (`43,387` / `43,899` params) | Critical matched controls isolating slow `M + fixed P` vs plastic `P_t` |
| **Plastic Neural** | 13. `PlasticCTM_FastP_T4` (`W64`) | `43,457` fixed + `96 M` + `512` online `P` (`44,065` total) | Primary plastic operator-acquisition witness (`Native` vs `Freeze` vs `ZeroP`) |

---

## 2. Preflight Quantitative Separation Proof (`120` Worlds / `1,920` Queries Verified)

| Executed Preflight Reference | Forced Acc (All) | Clipped NLL (All) | Brier | Coverage (`~Abstain`) | Identifiable Acc / NLL (`923 q`) | Unresolved Acc / NLL (`997 q`) |
|---|---:|---:|---:|---:|---:|---:|
| `NoSupportPrior` *(uniform)* | `0.33542` | `1.09861` | `0.66667` | `0.00000` (`100%` `Unknown`) | `0.34670 / 1.09861` | `0.32497 / 1.09861` |
| `ExactEpisodicLookup` | `0.33542` | `1.09861` | `0.66667` | `0.00000` (`100%` `Unknown`) | `0.34670 / 1.09861` | `0.32497 / 1.09861` |
| `NaiveRealLinear_LMS` *(wrong basis)* | `0.36250` | `1.16040` | `0.70315` | `1.00000` (`0%` `Unknown`) | `0.33369 / 1.16729` | `0.38917 / 1.15403` |
| **`ExactHypBank_GF3`** | **`0.64896`** | **`0.57048`** | **`0.34618`** | `0.48073` (`51.9%` `Unknown`) | **`1.00000 / 0.00000`** | `0.32397 / 1.09861` |
| **`IncrementalGF3_Gauss`** | **`0.64896`** | **`0.57048`** | **`0.34618`** | `0.48073` (`51.9%` `Unknown`) | **`1.00000 / 0.00000`** | `0.32397 / 1.09861` |

> **Key Preflight Methodological Guard:** Notice `NaiveRealLinear_LMS` scores **`0.33369 / 1.16729`** on mathematically identifiable modular linear queries because real-valued ridge regression cannot represent $(w \cdot x + b) \bmod 3$ wrap-around. Future `0B.2B` work MUST therefore include an algebra-matched `GF(3)` ordinary baseline alongside real linear LMS so plastic learners never win merely against an improperly specified linear basis!
