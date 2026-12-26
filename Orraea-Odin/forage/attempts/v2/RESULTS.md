# FORAGE-Ω-v2 — Frontier Hillclimb & Native Odin Verification

- **Campaign:** `ginger-kitsune-odin-lab-v01` / `forage-omega-v2`
- **Parent:** `forage-a001` (preserved unchanged)
- **Authority:** `proposed` · **Scientific qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Ocellus ABI slots used:** `0`
- **Hygiene:** `FRG_V2_HYGIENE float_hits=0 do_hits=0 bright_eye_hits=0` (`forage_hc.py` AST watchdog on `ForageCoreKernels`: zero-float, zero-div, zero-mod `PASS`)
- **Binary:** `C:/orraea-odin-target/forage/v2/forage_omega_v2.exe` (`432,128` B, SHA-256 `0f1fc1596175c562e7a513d093565feeb589eff40efcbacb475edb1763fc6a9f`)
- **Determinism:** `FRG_V2_DET_OK` (`FRG-V2-RECEIPT.json`, SHA-256 `0fb2f9c1407072d235d514c42d721a1a5b07cdd31e1015776ecdc456a3d44dea`)

## Frontier Suites & Ablations (`FRG-V2-RECEIPT.json`)

### HC1 · Mid-Ramp Settle Dwell on 512t Linear Ramp (`2% -> 34%`, 30 trials)
Format: `[mean_alarms_x10, late_det_30, final_mu_err_q8_mean, post34_calm_fp_30, post46_step_det_30]`.

| Policy | Metric Vector | Disposition |
| --- | --- | --- |
| `frozen_no_relock` | `[315, 30, 4501, 30, 30]` | Rejected (uncalibrated, `30/30` calm FP at 34%) |
| `imm_relock` (`a001` baseline) | `[26, 30, 776, 16, 30]` | Baseline (mid-ramp poisoning, `16/30` calm FP) |
| `dwell_8` | `[28, 29, 726, 9, 30]` | Strong |
| **`dwell_16`** | **`[28, 29, 759, 8, 30]`** | **Winner (`2×` fewer post-ramp FPs vs `imm_relock`, `30/30` post-step)** |
| `dwell_32` | `[26, 29, 1122, 10, 30]` | Rejected (lags ramp, higher `mu_q8` bias) |

### HC2 · Multi-Pin Adversarial Sensor Jamming (`K=16, A=32, B=20, n=10%, 120` trials)
Top-balanced (highest-information) pins permanently flipped.

| Stuck Pins | Hard | Soft (no div) | Soft + Visit-Div | Soft + Div + Quarantine (`qt=2`) |
| --- | --- | --- | --- | --- |
| `1` | `9/120` | `94/120` | `111/120` | **`116/120`** |
| `2` | `7/120` | `78/120` | `102/120` | **`109/120`** |
| `4` | `4/120` | `57/120` | `77/120` | **`90/120`** (`+33` vs no-div, `+86` vs Hard) |

**Quarantine threshold ablation (`100` trials, `[clean0_B16, clean15_B20, jam4_n10_B20]`):**
- `qt=1`: Odin `[100, 98, 74]` (Python `[100, 98, 78]`)
- **`qt=2`**: Odin **`[100, 98, 77]`** (Python **`[100, 98, 79]`**) — **winner in both**
- `qt=3`: Odin `[100, 96, 64]` (Python `[100, 94, 72]`)

> **Honest Python/Odin Parity Note:** In `qt` ablation only, Python advanced one `Rng` sequentially across `clean0 -> clean15 -> jam4`, whereas Odin re-seeded `75000 + qt*100 + tr` before each sub-trial. Both rank `qt=2` #1 and `qt=3` last. All other HC1, HC2 (`stuck_1/2/4`), HC3, and HC4 metrics match **bit-for-bit**.

### HC3 · Scale & Shannon Frontier (`K=16, 32, 64`, 60 trials, `15/16` zero-div early-stop)

| `K` | Noise `0%` (Shan / Full / ES / `q`) | `10%` (Shan / Full / ES / `q`) | `15%` (Shan / Full / ES / `q`) | `20%` (Shan / Full / ES / `q`) |
| --- | --- | --- | --- | --- |
| `K=16` | `4 / 60 / 60 / 4.0` | `8 / 57 / 53 / 6.6` | `11 / 58 / 57 / 10.6` | `15 / 58 / 58 / 11.8` |
| `K=32` | `5 / 60 / 60 / 5.8` | `10 / 58 / 53 / 8.9` | `13 / 57 / 55 / 12.4` | `18 / 52 / 50 / 15.4` |
| `K=64` | `6 / 60 / 60 / 7.0` | `12 / 58 / 55 / 11.2` | `16 / 56 / 56 / 15.6` | `22 / 59 / 58 / 17.4` |

### HC4 · Coupled `T9 × T10` 64-World Interventional DAG Planner
All 8 DAGs (`G0` Confounded, `G1` Direct `X->Y`, `G2` Mediated `X->M->Y`, `G3` `M->Y` only, `G4` Dual-OR, `G5` Dual-AND, `G6` No-XM Dual-OR, `G7` No-XM Dual-AND) are **100% observationally identical** (`obs_identical_all_8 = true`, `[32, 32]` over 64 worlds).
- **Exact deterministic minimax-halving:**
  - `4-DAG`: **`2` actions exact** (`do(X=1)` then `do(M=1)`), `4/4` isolated.
  - `8-DAG`: **`3` actions exact** (`log2(8) = 3` optimal), `8/8` isolated.
- **Noisy single-shot random-`U` interventions (`80` trials across `0%, 10%, 15%, 20%` noise, zero-float Q16/Q12 integer LUT):**
  - **Rejected ablation — Marginal Minimax Outcome Mass** (fooled by aleatoric `U` coin-flip entropy):
    - `4-DAG (B=16)`: `[60, 60, 59, 58] / 80` (`G0 = 0/20` at `n=0%`!)
    - `8-DAG (B=28)`: `[40, 43, 40, 45] / 80` (`G0, G4, G6, G7 = 0/10` at `n=0%`!)
  - **Winner — Zero-Div Pairwise TV-Separation Kernel** (`sum_{d1<d2} ((w1*w2)>>12) * ||P(.|d1,a) - P(.|d2,a)||_1`):
    - `4-DAG (B=16)`: **`[80, 77, 72, 67] / 80`** (`100%` at `n=0%`, `96.3%` at `10%`, `90.0%` at `15%`, `83.8%` at `20%`)
    - `8-DAG (B=28)`: **`[80, 80, 76, 76] / 80`** (`100%` at `0%` & `10%`, `95.0%` at `15%` & `20%`)

## Benchmarks (`FRG-V2-BENCH.csv`, single-host wall-time)

| Suite | Elapsed |
| --- | --- |
| `hc1_ramp512_dwell` | `60.62 ms` (`60,622,400` ns) |
| `hc2_multipin_jam` | `62.68 ms` (`62,676,600` ns) |
| `hc3_shannon_scale` | `58.54 ms` (`58,539,100` ns) |
| `hc4_coupled_dag` | `6.14 ms` (`6,139,400` ns) |
