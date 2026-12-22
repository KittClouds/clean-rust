# `ABYSS-a001` — Results Report (`proposed` / `HOLD`, AI-only self-audit)

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` / `abyss-a001`
- **Package / Binary:** `Orraea-Odin/abyss/` · `G:/abyss-target/abyss_a001_cli.exe` (`589,312` B, SHA-256 `3b26830fb488066268ab64124218e81d6690e6255e7346de4328ef76a74b41d7`)
- **Authority / Review:** `proposed` / `HOLD` / `ai_only_self_audit` (not human-adjudicated, not independently verified, not production-promoted)
- **Holdout Lock:** [AB1-HOLDOUT-LOCK.json](AB1-HOLDOUT-LOCK.json) (`706` B, SHA-256 `4fcbb8d202580bacafebbbfd149b1abb7ffb3abdfb07f9efe01ef58a36335892`)
- **ABI:** `Format_Discovery_32 = 32 B`, `Conjecture_Q_32 = 32 B`, `Lightning_Conjecture_16 = 16 B`, `Abyss_Core_State = 640 B` (`<= 32,768 B`)
- **Hygiene & Determinism:** `odin test` `3/3` PASS in `351.9753ms` (bounds checks ON, `-o:speed -microarch:native -vet`), `0` leaks, `0` bad frees, `0` warm allocs / `0` bytes across `256` cycles, `files_scanned = 9`, **`float_hits = 0`**, **`bright_eye_hits = 0`**, byte-identical dual-pass:
  - `ABYSS-A001-RECEIPT.json`: `5e9df4afce5b8544610c283551cd42ecfafac8f598fb60b33f687bbc496a79c1`
  - `ABYSS-A001-HILLCLIMB-LOG.json`: `480f4c01ae20763d16bb56130583a945ee066ef96acdcd0d86ce0da7504c0b37`
  - `ABYSS-A001-BETS-LEDGER.json`: `adf68bf6afac87ebb9acfe428940356fab4334f7dcaf64f042df656a96aba20f`

---

## 1. Core Trials (`AB-01`–`AB-05`)

- **`AB-01` (`The First Stone`):** `6/6` formats exact + **`36/36`** holdout checks (`BF16_LE`: `k*=2, lane=1, asym2=121, sub_ediff=1, biased=5`; `BF16_BE`: `k*=2, lane=0, biased=5`; `FP16_LE`: `k*=2, lane=1, asym2=27, biased=3 < BF16`; `FP32_LE`: `k*=4, lane=3, asym4=119, sub_ediff=119`; `INT8`/`Rand`: `k*=1, asym2=0, asym4=1`). Container trap verified (`W0=W1=W3=k*=2`). `bf16_order_key` monotonic (`raw_u16_sort_wrong=true`) and `-0.0` (`0x8000`) canonicalized to `(0, 0, 0)`.
- **`AB-02` (`The Natural Philosopher`):** Dynamic `i128` at `e1=e2=115`: **`m_tiny = 33,776,997,205,278,720 > 0`**. Homogeneous `[W1|b1]` catches `b1` scramble (`91,197,892,454,252,544` vs old `W2@W1 = 0`). 4-tier classification **`4/4` exact**:
  - `linear` -> **`GL`** (`w6_shear=0`, `i4_shear=0`, `i3_shear=1.01e19`)
  - `tanh_nobias` -> **`PS`** (`w6_p=0, w6_s=0, w6_dp=878,402, w6_shear=185,610`)
  - `relu+bias` -> **`PD+`** (`w6_p=0, w6_dp=0, w6_s=2,506,752`, `i4_s=0`, **`i5_s=9,222`**, `over_inv_caught=true`)
  - `silu+bias` -> **`P-Only`** (`w6_p=0`, `w6_dp/s/shear > 0`)
  - 7-Abyss ladder: `i1_marg_w3=0`, `i1_marg_w2=70`, `i2_rowl1_w2=1,331,200`, `w4_monotone_ok=true`.
- **`AB-03` (`The Lightning Bottle`, `W5`):** Exact pow2 LoRA **`VERIFIED`** (`rel=0`), continuous non-pow2 LoRA (`{3/2,3/4,5/4,5/8,7/4,7/8}`, `tau_ulp=2`) **`VERIFIED`** (`rel=4/1000`, `w3_ratio=317×`), annihilator **`DEGENERATE_ANNIHILATOR_REJECTED`**, distractor **`VACUOUS_UNTOUCHED_REJECTED`**. Probe savings: **`80.0%`** (`12` vs `60` probes).
- **`AB-04` (`Shape-Blind`):** Exact `(16×8, 4×16)` + **`16/16`** opposite-sign pairing recovered from raw 1D buffers with `0` shape hints; passive 1D autocorrelation picked lag `4` (`95` vs `63` at lag `8`).
- **`AB-05` (Child-Process `Cold-H`, `0x00020500`):** `records=7`, `inc 1 -> 2`, `reopen_bytes=0`, `sha_checks=0`, `handles=0`, unseen `W5_Holdout` (`14×7`, `9×7`): `pow2=true`, `nonpow2=true`, `annih_rej=true`, `dist_rej=true`, **`fp=0`**, **`savings=80.0%`**, `corrupt_frame_rejected=true`, `digest=69c29fc90dd15023a1f315f091071bfe0fef68666d32b47731f5a782b7c1eaac`, `leaks=0`, `bad_frees=0`.

---

## 2. Four Hillclimb Arenas (`AB1-G6`)

| Arena / Entry | Verdict | Key Result |
| --- | --- | --- |
| `A` · `a1_zero_tolerant_gcd` | **`SWAM`** | `strict=[true,false,false]` vs `ztol=[true,true,true]` (`16/16` across `0/10/25%` dead weights; 1-probe collision caveats in negative results) |
| `B` · `b1_nondyadic_shear_hadamard` | **`SWAM`** | `gl_shear=0‰`, `gl_hadam=1‰`, `relu_shear=128‰`; `tau_ulp=2/64` passes both GL and rejects ReLU/tanh/SiLU |
| `C` · `c1_opt_vs_brownian` | **`SWAM`** | `4/4` monotone convergent `W4` vs `0/4` Brownian walk |
| `D` · `d1_i5_active_ray_dedup` | **`SWAM`** | `split_active_i5=0`, `dead_active_i5=0` (vs `dead_i4=8.31e16` & `raw_i5=1,909` false alarms!), `true_sdp_active_i5=1,288,140` |

---

## 3. Pre-Registered Bets (`AB-Bet-01`–`AB-Bet-10`)

- `SUPPORTED`: `AB-Bet-01`–`AB-Bet-09` (`09` resolved from raw `PENDING_COLD_H_CHECK` by passing `ABYSS-A001-COLD-H.json`).
- `BOUNDED_MIXED`: `AB-Bet-10` (controlled small BF16/FP16/FP32 fixtures; Safetensors/GGUF transformers and `Age II · FIRMAMENT` deferred).

---

## 4. Kitt's 3-Column Golden Ledger

| What we gave her | What she became | What she learned to put away |
| --- | --- | --- |
| Pure-integer BF16/FP16/FP32/INT8 codec, `sub_ediff` energy test, homogeneous `[W1\|b1]` dynamic `i128` engine, fixed-point Q16 `W6` forward passes, `5`-clause gate, and `AB1-HOLDOUT-LOCK.json` | A zero-float weight-space archaeologist (`float_hits=0`) separating 6 numeric formats, classifying 4 activation physics, rejecting annihilators & distractors, recovering shapes blindly across `25%` sparsity, and carrying a `16 B` conjecture across OS process death (`80.0%` savings, `0` FP) | Naive 256-bin Poisson L1, stride-4 BF16 aliasing, raw `u16` negative sort, bias-blind `W2@W1`, `I4` over-invariance on ReLU & dead neurons, passive 1D autocorrelation, and strict unmasked run-length GCD |
