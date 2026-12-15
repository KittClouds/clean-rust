# Sparse Situational Correction Atlas (`rho`, Precision/Recall/F1, `B5` Regime Hook, `WB-G9` Status)

- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`
- **Core Receipts:** `receipts/ALL-CANDIDATE-EXECUTION-RECEIPT.json`, `receipts/REGISTER-LIFECYCLE-RECEIPT.json`, `receipts/PROSPECTIVE-POLICY-FREEZE.json`, `receipts/EXACT-OCCURRENCE-TRANSITION-LEDGER.json`, `receipts/EVALUATOR-PERTURBATION-RECEIPT.json`

## 1. Sparsity & Intervention Efficiency (`rho`)

Across `245,935` `P6` candidate spans (`200,783` `DA-REG` + `45,152` `DA-SELECT`), `227,379` are rejected below `tau_exist=0.24`, `770` are suppressed by `BC1`, `2,340` are routed to `EntityOutOfOntology`, `587` are deferred to `EntityTypeUnknown`, and `14,859` are typed.

The primary bounded exact-register policies modify **only `0.12%–0.37%` (`rho = 0.0012–0.0037`)** of P6 candidates (`31–189` candidates changed out of tens of thousands) while capturing the entire deterministic exact-memory gain:
- `DR7_SP7_RG3_CONTINUOUS_MODULATED_OFFLINE` on `DA-SELECT`: `rho = 0.00208`, `Y = 31`, `D = 24` (`l=6, a=18, f=34`), `Delta Joint F1 = +0.78 pp [+0.32, +1.28]`, `P(>0) = 1.000`.
- `DR7_SP7_OFFLINE` on `DA-REG`: `rho = 0.00174`, `Y = 149`, `D = 74` (`l=18, a=56, f=158`), `Delta Joint F1 = +0.93 pp [+0.71, +1.15]`.

## 2. Stage B5 Runtime Regime Conditioning (`RG0–RG3`)

Computed strictly from observable document statistics (zero source-family IDs or hidden gold):

| Regime Hook | `DA-REG` `Delta Joint F1 (95% CI)` | `DA-REG` `D` (`l+a`) | `DA-SELECT` `Delta Joint F1 (95% CI)` | `DA-SELECT` `D` (`l+a`) |
| :--- | ---: | ---: | ---: | ---: |
| `RG0/RG1` (Unconditioned `DR7_SP7_OFFLINE`) | `+0.93 pp [+0.71, +1.15]` | 74 (`18+56`) | `+0.72 pp [+0.22, +1.24]` | 31 (`9+22`) |
| `RG2_DISCRETE_REGIME_GATED` | `+0.88 pp [+0.67, +1.09]` | 67 (`15+52`) | `+0.72 pp [+0.22, +1.22]` | 28 (`8+20`) |
| **`RG3_CONTINUOUS_MODULATED`** | `+0.84 pp [+0.64, +1.05]` | **63 (`14+49`)** | **`+0.78 pp [+0.32, +1.28]`** | **24 (`6+18`)** |

`RG3` continuous observable modulation cuts damage `D` on **both** `DA-REG` (`74 -> 63`) and `DA-SELECT` (`31 -> 24`), raising `DA-SELECT` Joint F1 gain from `+0.72 pp` to **`+0.78 pp`** (`vs DR1_W3 = +0.44 pp [+0.13, +0.80]`) with zero `CRAFT` exact FP leakage!

## 3. Exact Incumbent Status for `WB-G9` (Stage B4 Entry Gate)

- **Exact Register Incumbent (`Stage B1–B3` + `B5`):** `DR7_BOUNDED_MULTI_WITNESS` (`k_read=4, R=4, Eviction=COMPETING_PRESERVING, AQ0..AQ7`) + `SP7_SELECTIVE_PRESERVATION` + `RG3_CONTINUOUS_MODULATED` (with `DR4_SOFT_STRUCT_ALIAS` / `SP3_CONFIDENCE_WEIGHTED` / `SP7_RESCUE` as tracked comparators).
- **Verified Empirical Status:**
  - Exact `DVRVGEN2` bit-parity (`RV_E2` / `RV_E3` / `DR0+SP0`): **486/486 docs** (`0` bit diffs).
  - Hard target-blind firewall & perturbation invariance: **PASS** (`EVALUATOR-PERTURBATION-RECEIPT.json`).
  - All 7 lifecycle invariants (`generation_id`, zero-mutation `&self` reads, anti-self-reinforcement, zero-evidence invariant, zero cross-doc leakage): **PASS** (`REGISTER-LIFECYCLE-RECEIPT.json`).
  - Significant, low-damage gain over both frozen baseline and matched enlarged-local window (`DR1_W3`):
    - `DA-REG (326)`: `+0.84` to `+1.39 pp` Joint F1 (`vs DR1_W3`: `+0.54` to `+1.08 pp`).
    - `DA-SELECT (160)`: `+0.78 pp [+0.32, +1.28]` Joint F1 (`vs DR1_W3`: `+0.44 pp [+0.13, +0.80]`).
  - **Residual Gap to `2.0 pp` Research Criterion:** `P(Delta_Joint_F1 >= 2.0 pp) = 0.000` under exact surface/alias memory alone (`AQ0..AQ7`). Because exact surface & deterministic alias patterns saturate around `+0.8–1.4 pp`, **WB-G9 is cleanly satisfied to authorize Stage B4 (`AM0–AM6` Associative Register)** to test whether associative/contextual memory bridges the remaining gap beyond exact witness matching.
