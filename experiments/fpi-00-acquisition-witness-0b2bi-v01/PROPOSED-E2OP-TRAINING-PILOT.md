# Proposed `E2-OP` Matched Training Pilot Specification (`DESIGN_ONLY` — No Training Executed)

- **Campaign:** `fpi-00-acquisition-witness-0b2bi-v01` (`FPI-00-0B2B-I-INSTRUMENT-V01`)
- **Posture:** **Prospective Pilot Design Proposal for Scientist 1 Review** · `execution_authorized: false` · `Qualification: HOLD`
- **Training Executed Here:** **ZERO epochs, ZERO gradient steps, ZERO confirmation runs.**

---

## 1. Exact `W64` Parameter & Mutable State Census (`d_in = 32`, `d_out = 3`, `d_fb = 20`)

Verified directly from `compute_w64_e2op_parameter_census()` across fresh random-init `W64` backbones matching the exact `E2-OP` ABI (zero checkpoints touched):

| Model Class (`W64`) | Fixed Learnable Params | `mutable_h` | `allocated_M` (`payload+meta`) | `mutable_P` (`2x16x16`) | Total Model + Fast State | Role |
|---|---:|---:|---:|---:|---:|---|
| `StaticClassifier_W64` | `6,467` | `0` (`64` act) | `0` | `0` | `6,467` | Query-only non-adaptive sanity |
| `R0_Plain_GRU_W64` | `35,619` | `64` | `0` | `0` | `35,619` | Plain recurrent baseline |
| `R1_Addressable_Fixed_GRU_W64` | `35,619` | `512` (`8x64`) | `0` | `0` | `35,619` | Addressable fixed recurrence |
| `CTM_Base_T1_W64` | `41,931` | `64` | `0` | `0` | `41,931` | Fixed CTM (`T=1`) |
| `CTM_Base_T4_W64` | `41,931` | `64` | `0` | `0` | `41,931` | Fixed CTM (`T=4` ticks) |
| `CMM_MDisabled_T4_W64` | `43,387` | `64` | `0` | `0` | `43,387` | Backbone ablation (`M=0, P=0`) |
| `CMM_Ctrl_T4_W64` | `43,387` | `64` | `96` (`64+32`) | `0` | `43,483` | Matched slow-memory control (`P=0`) |
| `CMM_MatchedFixedP_T4_W64` | `43,899` | `64` | `96` | `0` | `43,995` | Slow `M` + fixed `P_fix` (`512` params) |
| **`PlasticCTM_FastP_T4_W64`** | **`43,457`** | **`64`** | **`96`** | **`512`** | **`44,065`** | **Adaptive operator learner (same update law)** |

*(Initial pilot targets `W64` across **`2` independent seeds**; `W32` (`~13.8k` params/model) stays a separately costed future extension if `W64` succeeds.)*

---

## 2. Population Allocation & Reference Solver Expenditures

- **Disjoint Rule Splits (`243` total `GF(3)^4` affine rules):**
  - `DEV_PREFLIGHT_0B2B`: `27` rules (constructor & solver sanity — no model training)
  - `DEV_TRAIN_0B2B`: `135` rules (`~8` epochs x `1,080` episodes spanning `(r, k)` cells, immediate support `4..32` -> query `16` = mean `31.2` steps/ep)
  - `DEV_TUNE_0B2B`: `27` rules (`240` worlds; hyperparameter lock for online linear & SGD comparators)
  - `DEV_CONFIRM_0B2B`: `54` rules across `10` cells x `12` clusters x `6` worlds = `720` worlds (`11,520` held-out queries — strictly unopened here)
- **Exact Reference Solver Cost (Measured):** `120` worlds (`1,920` queries) with BOTH independent exact solvers + population build + census took **`2.5625 CPU-s`** -> projecting **`~12–16 CPU-s`** for complete `DEV_CONFIRM_0B2B` reference oracle generation!

---

## 3. Budget Reconciliation (`2,400 CPU-s` Readiness vs `6,500` / `10,800` Planning Caps)

Reconciling the apparent budget conflict between [`RESOURCE-FEASIBILITY-AND-DEFERRED-SCOPE.md`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/RESOURCE-FEASIBILITY-AND-DEFERRED-SCOPE.md) (`6,500` `W64` / `10,800` `W64+W32`) and `PROPOSED-STAGE-0B2B-READINESS.md` (`2,400 CPU-s`):

| Future Execution Option | Scope Covered | Estimated CPU (`s`) | Recommended Cap (`CPU-s`) | Memory Guard |
|---|---|---:|---:|---|
| **Option 2B-Diag (`2,400s`)** | Train `W64` **`2` primary architectures ONLY** (`PlasticCTM` + `CMM_MatchedFixedP`, `2` seeds, `<= 8` epochs) + deterministic refs + causal probes on `720` `DEV_CONFIRM_0B2B` worlds | `~1,400–1,850` | **`2,400 CPU-s`** | `<= 650 MiB` inc RSS |
| **Option 2B-Full-W64 (`6,500s`)** | Full `8`-architecture `W64` ladder (`x 2` seeds = `16` fits) + `DEV_TUNE` + `DEV_CONFIRM_0B2B` + full `T0..T5 x C0..C3` transplant matrix | `~4,200–5,300` | **`6,500 CPU-s`** | `<= 750 MiB` inc RSS |
| **Option 2B-Dual-Width (`10,800s`)** | Full `W64 + W32` (`32` fits) + transplant matrix | `~7,800–8,900` | **`10,800 CPU-s`** | `<= 850 MiB` inc RSS |

**Explicit Reconciliation Statement:** The `2,400 CPU-s` figure is feasible **only** for a bounded **`2`-architecture `W64` diagnostic pilot** (`Option 2B-Diag`); a full `8`-architecture `W64` matched ladder + transplant matrix **cannot** fit under `2,400 CPU-s` and requires the full **`6,500 CPU-s` planning cap** (`10,800` if adding `W32`).

---

## 4. Mandatory Pilot Gate & Stop Conditions

1. **`DEV_PREFLIGHT_0B2B` Constructor Sanity (`<= 15 CPU-s`):** `ExactEpisodicLookup` `<= 0.45` (`<= split_no_support_ceiling + 0.03`), `IncrementalGF3_Gauss == ExactHypBank_GF3` (`100%`), `0` support/query overlaps.
2. **Epoch Wall & Early-Stop Guard:** Cap `DEV_TRAIN_0B2B` to `<= 12` epochs with early stop once `DEV_TUNE_0B2B` `identifiable_clipped_logloss` plateaus (`< 1e-3` gain over `2` epochs) OR before exceeding `75%` of authorized CPU budget so confirmation always fits cleanly.
3. **Failure Escalation:** Abort immediately if any child exceeds `1,800 s` wall, `2,048 MiB` inc RSS, or if host avail RAM drops below `2,048 MiB`.
