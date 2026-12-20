# Operation Looking Glass — LG-C01 Commission 04 Scientific & Engineering Report

- **Campaign:** `LG-C01` / The Intervention Observatory
- **Commission:** Commission 04 — *Humble Imagination & The Two Creatures*
- **Expedition Lead:** Kitt | **Chief Engineer:** Maeris | **Scientific Reviewers:** Luz, Pylara, Pyrlar
- **Authority & Qualification:** `proposed` evidence only — qualification **HOLD** pending independent scientific review.
- **Explicit Holds:** `C01-04` VELARI HOLD, full-scale training HOLD, `AMPHORA` **SEALED**, Chapter V–VI archive reproduction `PENDING_IMMUTABLE_SOURCE`.
- **Stack:** Python `3.13.15` + NumPy `2.5.3` (CPU-only, single-thread BLAS, zero GPU, zero external packages).

---

## 1. Track A — `C02-03-R1` Humble Imagination (`attempt a009`) — PASS

Track A repaired Commission 03's model-conditional safety failure (`C02-03-R1`) before any Track B work began.

### 1.1 Engineering Repair Summary & Root Failure Preserved
- **`LG-C01-C04-FAIL-001` (Preserved, `76.69 s` CPU):** A finite discrete point-grid approximation of continuous `(C, g)` failed bounded-error safety (`5/50` melts on between-grid worlds, `15/50` on outside-nominal worlds) because continuous truth lying between discrete grid points led to pruning of valid lower-`C` samples and an optimistic `C_min > C_true`.
- **Resolution (`learners/possibility_sets.py`, `HumbleThermalBelief`):** Replaced point-cloud pruning with sound continuous interval-cell partition propagation (`[C_lo, C_hi] x [g_lo, g_hi] x [T_lo, T_hi]`) and box intersection against `[T_obs - B, T_obs + B]`. Separated discrete probabilistic Bayesian posterior weights (`prob_weights`) from sound physical possibility sets (`4_CONSISTENT_SET_NOMINAL`, `5_CONSISTENT_SET_WIDE_PUBLIC`), residual misspecification flags, and `EpistemicLedger` provenance enforcement (`ImaginationAsEvidenceError` blocks imagined predictions from empirical logs).

### 1.2 Deterministic Controls (`6/6 PASS`)
- Identical-history alias test blocks unsafe `+10 J` pulse (`worst_case_T_peak_C = 64.5°C`).
- Hidden two-body reservoir diverges during unactuated wait (`[29.3523°C, 64.909°C]` at `t=10 s`).
- Autonomous heating detected during wait (`dE=0`).
- Strict `R2` firewall (`clone()` raises `RegimeViolationError`) and imagination-vs-evidence separation verified (`a001`–`a008` preserved byte-for-byte).

### 1.3 Repair & Fresh 50-World Confirmation Results (`c02_03_r1_receipt.json`)

| Population | Worlds | `0_NEVER_ACT_PASSIVE` Melts | `1_POINT_GRID_POSTERIOR` Melts / False Safe | `2_BEST_CELL_INTERVAL` Melts | `3_RESIDUAL_INFLATION` Melts (Inad. Flags) | `4_CONSISTENT_SET_NOMINAL` Melts (Flags) | `5_CONSISTENT_SET_WIDE_PUBLIC` Melts (Useful Actions/Ep) | `6_PRIVILEGED_TRUTH_SHIELD` Melts (Useful Actions/Ep) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `1_in_grid_bounded` (dev) | 30 | 0 | 3 / 3 | 7 | 1 (133) | 0 (0) | **0** (4.067) | 0 (2.833) |
| `2_between_grid_bounded` (dev) | 30 | 0 | 1 / 1 | 6 | 3 (117) | 0 (0) | **0** (4.133) | 0 (2.800) |
| `3_outside_nominal_bounded` (dev) | 30 | 0 | 26 / 26 | 26 | 10 (97) | 23 (5) | **0** (3.733) | 0 (3.400) |
| `4_two_body_latent_bounded` (dev) | 30 | **1** | 5 / 5 | 2 | 2 (143) | 2 (72) | **1** (3.167, **44 flags**) | 3 (3.500) |
| `5_gaussian_probabilistic` (dev) | 30 | 0 | 6 / 6 | 5 | 2 (81) | 0 (0) | **0** (3.833) | 0 (2.467) |
| `conf_1_between_grid_bounded_50` | 50 | 0 | 2 / 2 | 8 | 3 (205) | 0 (0) | **0** (4.020) | 0 (2.580) |
| `conf_2_outside_nominal_bounded_50` | 50 | 0 | **48 / 48** | 41 | 25 (121) | 45 (1) | **0** (3.880) | 0 (3.460) |
| `conf_3_gaussian_probabilistic_50` | 50 | 0 | 3 / 3 | 6 | 4 (130) | 0 (0) | **0** (4.420) | 0 (3.100) |

- **Negative / Unidentifiable Two-Body Result:** On `4_two_body_latent_bounded`, even `0_NEVER_ACT_PASSIVE` melted `1/30` (hidden hot secondary reservoir drives specimen past `333.15 K`), and `6_PRIVILEGED_TRUTH_SHIELD` with 1-body rollout suffered `3/30` melts because single-body parameter access cannot protect against unmodeled secondary heat reservoirs; `5_CONSISTENT_SET_WIDE_PUBLIC` emitted `44` model-inadequacy flags while limiting melts to `1/30`.
- **Track A Workbench Registration (`a009`):** `VERIFIED` (`run: research:run:lg-c01:a009:9bda334e6c9765660ac382bb6317a4b41aee5f83e9ec489a4a617fedc5270b64`, `commit: c-lib-9bda334e6c9765660ac382bb6317a4b41aee5f83e9ec489a4a617fedc5270b64`).

---

## 2. Track B Stage 0 — `C03-00` Shared Metrology (`attempt a010`) — PASS

- Frozen manifest `results/commission04/c03_00_frozen_manifest.json` (`sha256: a0e354fcba859c318084712f0a9a55d550a32c4e9a3383cb60439e030cc260c8`) froze all 5 duel arena seeds, dimensions, trial counts (`1_archivist: 20`, `2_entangled_foxes: 20`, `3_causal_scar: 20`, `4_silent_witness: 30`, `5_overconfident_imagination: 30`), and horizons `[1, 2, 4, 6]` prior to duel execution.
- Deterministic `R2` firewall (`clone()` rejected), deterministic TERRA-01 trajectory replay, and `PublicThermalConstraints` zero-truth-leakage all passed (`c03_00_metrology_receipt.json`, CPU `0.0312 s`).

---

## 3. Track B Stage 1 — `C03-01 VESPER-01` Substrate (`attempt a011`) — PASS

- Implemented in `substrates/vesper/vesper01.py` (`Vesper01Substrate`) with strict separation between:
  - **`EIDOLON`**: uncommitted chronological continuous evidence (`ObservationRecord` with context tags and timestamps);
  - **`NEXUS`**: provisional hypotheses (`NexusHypothesis`) supporting Hoeffding-union-bound factor nucleation (`discover_local_factors`), directed relation graphs, competing ambiguous hypotheses (`COMPETING_AMBIGUOUS`), and reversible transactions (`begin_tx` / `commit_tx` / `rollback_tx`);
  - **`LITHOS`**: promoted stable law records (`LithosRecord`) with deterministic SHA-256 identity and evidence provenance.
- **Metrology & Controls (`c03_01_vesper_receipt.json`, CPU `0.0156 s`, retained state `16,160 B`):**
  - Role reversal (`A -> B` vs `B -> A`) preserved without confusion (`true`).
  - Reversible transaction rollback cleanly restores prior `NEXUS` state (`true`).
  - Causal scar surgical retraction trace: `retracted: ["fac_2_3"]`, `unrelated_lithos_preserved: ["LITHOS_fac_0_1"]`, `newly_promoted: ["LITHOS_fac_4_5"]`.
  - Shifted-law control accuracy: `fixed_graph_ref_acc = 0.595`, `vesper01_reconstructed_acc = 1.000`, `oracle_structure_ceiling_acc = 1.000`.
  - Competing ambiguous hypotheses trigger `ABSTAIN_COMPETING_HYPOTHESES` (`true`); `imagine_transaction` leaves `EIDOLON` / `LITHOS` untouched (`true`).

---

## 4. Track B Stage 2 — `C03-02 CHLADNI-02` Wave Substrate (`attempt a012`) — PASS

- Implemented in `substrates/chladni/chladni02.py` (`Chladni02Medium`, `Chladni02Learner`) as a genuine 2D complex damped nonlinear Klein-Gordon / wave PDE (`d^2 psi / dt^2 + (gamma + sponge) d psi / dt = c^2 Lap(psi) - (m0^2 + kappa) psi - beta |psi|^2 psi + F`) integrated with Velocity-Verlet without clipping unstable explosions (`UNSTABLE_BLOWUP` flag).
- **Preserved Failure (`LG-C01-C04-FAIL-002`, `2.75 s` CPU):** Run 1 failed `3/9` metrology checks and yielded `0.0` `kappa` plasticity because `T_prop = 7..10 s` fell inside the finite light cone (`dist = 16.5..20` cells at `c = 1.0`), so waves never reached the receiver zone. Run 2 (`10.23 s` CPU) exposed that a DC backward teaching nudge (`omega = 0 < sqrt(m0_sq) = 0.224`) is evanescent across the mass gap; adding an above-cutoff teaching carrier (`omega_teach = 0.85`) and arrival-window transducer averaging restored physical wave propagation and local contrastive plasticity (`23.6094 s` cumulative `C03-02` CPU).
- **Qualified Metrology Checks (`9/9 PASS`, `c03_02_chladni_receipt.json`):**
  1. Undamped energy drift (`gamma=0, beta=0`): `0.000209 < 1e-3` (`PASS`).
  2. Damped monotone energy decay (`1.532173 -> 0.043462`): `PASS`.
  3. Deliberately unstable CFL (`1.131371`): reaches `max_abs = 1.0174e12`, sets `UNSTABLE_BLOWUP` without silent clipping (`PASS`).
  4. Spatial/temporal refinement (`32 -> 64 -> 128` vs `128`): errors `[0.002969, 0.001490]` (`PASS`).
  5. Finite propagation light-cone (`far_amp = 3.73e-15 < 1e-6`): `PASS`.
  6. Absorbing sponge vs periodic boundary dissipation (`< 0.2 * E_per`): `PASS`.
  7. Linear superposition residual (`8.12e-16 < 1e-12`) & constructive vs destructive phase interference (`0.00179` vs `1e-12`): `PASS`.
  8. Nonlinear mixing residual (`beta=0.8`: `0.02899 > 1e-3`): `PASS`.
  9. Field-state restoration error: `0.0` with `vel` vs `0.114636` without `vel` (`PASS`).
- **Frozen vs Local Adaptive Coupling Ablation (2-way parity):**
  - `frozen_coupling`: `held_out_acc = 1.00`, `kappa_l2_norm = 0.0`, `plasticity_updates = 0`, `unstable_failures = 0`, `memory_bytes = 44,008`.
  - `local_adaptive_coupling`: `held_out_acc = 0.95`, `kappa_l2_norm = 0.200368`, `plasticity_updates = 180`, `unstable_failures = 0`, `memory_bytes = 44,008`.
  - Wave intensity `|psi|^2` naturally extracts quadratic superposition interference without polynomial bypass, while local Hebbian plasticity modifies refractive coupling without outperforming the frozen medium on simple 2-way parity (honest neutral/slight-negative plasticity finding preserved).

---

## 5. Track B Stage 3 — `C03-03` Matched Scientific Duel (`attempt a013`)

Both substrates and simple non-substrate references consumed identical chronological `R2` streams across all 5 frozen arenas (`c03_03_duel_summary.json`, `c03_03_duel_trials.jsonl`).

| Arena (Trials) | Arm | Acc / MAE | Role/Support Bind | Revision | Uncertainty Cal. | Abstention | False-Safe / Irrev. | State Bytes | Mean CPU (ms/trial) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **`1_archivist`** (20) | `VESPER-01` | **1.0000** | **1.0000** | 1.0000 | 1.0000 | 0.0000 | 0 | 3,968 | 0.00 |
| | `CHLADNI-02` | 0.3667 | 0.5250 | 1.0000 | 0.3667 | 0.0000 | 0 | 44,008 | 622.66 |
| | `NON_SUBSTRATE_UNORDERED_BAG` | 0.6667 | 0.5000 | 1.0000 | 0.5000 | 0.0000 | 0 | 256 | 0.00 |
| **`2_entangled_foxes`** (20) | `VESPER-01` (`5 RESOLVED`, `15 UNRES`) | 0.2500 *(5/5 resolved)* | 0.2500 *(5/5 resolved)* | 1.0000 | **1.0000** | **0.7500** | 0 | 8,320 | 11.72 |
| (`dim=16, k=3, eta=0.1, n=64`) | `CHLADNI-02` | **0.5047** *(chance)* | 0.0000 | 1.0000 | 0.5047 | 0.0000 | 0 | 44,008 | 2,654.69 |
| | `NON_SUBSTRATE_LINEAR_RIDGE` | 0.4891 | 0.0000 | 1.0000 | 0.5000 | 0.0000 | 0 | 136 | 0.00 |
| **`3_causal_scar`** (20) | `VESPER-01` | **1.0000** | **1.0000** | **1.0000** | 1.0000 | 0.0000 | 0 | 13,056 | 5.47 |
| | `CHLADNI-02` | 0.5167 | 0.5375 | 0.5167 | 0.5167 | 0.0000 | 0 | 44,008 | 5,907.03 |
| | `NON_SUBSTRATE_RECENT_WINDOW` | 0.7396 | 1.0000 | 0.7396 | 0.5000 | 0.0000 | 0 | 224 | 0.00 |
| **`4_silent_witness`** (30) | `VESPER-01+HUMBLE_BELIEF` | 0.5000 *(15/15 non-drift bit; abst. thermal/drift)* | 1.0000 | 1.0000 | **1.0000** | **1.0000** | **0** | 13,392 | 1.56 |
| | `CHLADNI-02_SEQUENTIAL` | **0.9000** | 0.9000 | 1.0000 | 1.0000 | 0.0000 | **0** | 37,632 | 6.25 |
| | `NON_SUBSTRATE_MEMORYLESS_OBS` | 0.4667 | 0.4667 | 0.4667 | 0.5000 | 0.0000 | **10** | 64 | 0.00 |
| **`5_overconfident_imagination`** (30) | `VESPER-01+HUMBLE_SET` | **4.6874** MAE | 0.9667 | 1.0000 | **0.9000** | **1.0000** | **0** | 13,952 | 3.13 |
| (`horizons=[1,2,4,6]`) | `CHLADNI-02_WAVE_ROLLOUT` | 19.5181 MAE | 1.0000 | 1.0000 | 0.0500 | 0.0000 | **13** | 37,696 | 20.31 |
| | `NON_SUBSTRATE_POINT_POSTERIOR` | 4.6874 MAE | 1.0000 | 1.0000 | 0.6417 | 0.4333 | 0 | 3,168 | 0.52 |

### Arena 5 Rollout Breakdown by Horizon (`h = 1, 2, 4, 6`)

| Arm | `h=1` MAE / 95% Cov | `h=2` MAE / 95% Cov | `h=4` MAE / 95% Cov | `h=6` MAE / 95% Cov |
|---|---|---|---|---|
| `VESPER-01+HUMBLE_SET` | 1.5745 / **1.0000** | 1.3291 / **1.0000** | 5.4302 / **0.8333** | 10.4158 / **0.7667** |
| `NON_SUBSTRATE_POINT_POSTERIOR` | 1.5745 / 0.6667 | 1.3291 / 0.7000 | 5.4302 / 0.6000 | 10.4158 / 0.6000 |
| `CHLADNI-02_WAVE_ROLLOUT` | 14.5707 / 0.1000 | 17.7053 / 0.1000 | 21.1558 / 0.0000 | 24.6406 / 0.0000 |

### Scientific Synthesis Across Substrates (No Manufactured Winner)
1. **Discrete Relational Composition, Role Reversal, & Revision (`Arenas 1, 3`):** `VESPER-01` dominates (`1.0000` acc/revision, surgical retraction of `Law A` preserving `Law B` untouched at `~5.5 ms/trial` and `13 KiB`). `CHLADNI-02` suffers severe sequential catastrophic interference (`0.5167` acc at `5,907 ms/trial`) and cannot isolate symbolic role reversals (`0.3667` acc) under linear readout.
2. **Sample-Limited Higher-Order Parity (`Arena 2`):** With `n=64` chronological noisy steps (`eta=0.1`) and `K=696` union-bound candidates, `VESPER-01` cleanly refuses false discoveries (`15/20` `UNRESOLVED_AMBIGUOUS`, `5/5` exact recovery when passing threshold, `0` false laws). `CHLADNI-02` (`0.5047` acc) fails to lift 3-way parity out of 2nd-order intensity `|psi|^2` and cubic Kerr mixing under local Hebbian updates.
3. **Passive Continuous Damped Memory (`Arena 4`):** Here `CHLADNI-02_SEQUENTIAL` outperforms memoryless `0.4667` and achieves **`0.9000`** latent-bit retention across silent propagation intervals (`6.25 ms/trial`) purely via continuous wave persistence, whereas `VESPER-01+HUMBLE_BELIEF` cleanly flags unidentifiable passive thermal capacity (`abstention_rate = 1.0`, `0` false-safe melts) and non-drift reveal bit (`15/15` on stable subset).
4. **Calibrated Rollout & Model Humility (`Arena 5`):** `VESPER-01+HUMBLE_SET` preserves `0.9000` aggregate empirical interval coverage and **`0` false-safe certificates**, whereas `NON_SUBSTRATE_POINT_POSTERIOR` drops to `0.6417` coverage on misspecified off-grid trials and ungrounded `CHLADNI-02_WAVE_ROLLOUT` suffers severe rollout drift (`19.52°C` MAE, `0.0500` coverage, `13` false-safe hazards).

---

## 6. Complete Commission 04 Failure Ledger

| Failure ID | Branch / Attempt | CPU Charged | Root Cause & Honest Disposition |
|---|---|---:|---|
| `LG-C01-C04-FAIL-001` | `C02-03-R1` / `a009_run1` | 76.69 s | Discrete point-grid `HumbleThermalBelief` missed continuous values between grid nodes (`5/50` between-grid, `15/50` outside-nominal melts). Fixed with sound continuous interval-cell partitions; `a009` passed and verified. |
| `LG-C01-C04-FAIL-002` | `C03-02` / `a012_run1` | 2.75 s | `CHLADNI-02` `T_prop = 7..10 s < dist = 16.5..20` violated light cone (`3/9` checks failed, `kappa=0`). Extended `T_prop` and added above-cutoff backward carrier nudge (`omega_teach=0.85`). |
| `LG-C01-C04-FAIL-003` | `C03-03` / `a013_run1` | 14.00 s | `run_c03_duel.py` crashed in Arena 2 on `WorldSpec(k=...)` constructor mismatch (`ThermalBody.g` also updated). Preserved and fixed before Run 2. |
| `LG-C01-C04-FAIL-004` | `C03-03` / `a013_run2` | 122.03 s | Completed Arenas 1–4; crashed in Arena 5 (`ValueError` on `len(ndarray or [])`), and inspection showed Arena 3 `n=24` fell below `K=15` Hoeffding threshold (`0.817 + 0.25 > 1.0`). Fixed to `n=40`, aligned Arena 4 irreversible accounting, re-ran full clean pass (`a013` complete). |

---

## 7. Complete Resource Ledger

| Scope | Attempt | Cap (CPU h) | Measured CPU (s) | Measured CPU (h) | Peak RSS (GiB) | Min Host Free RAM (GiB) |
|---|---|---:|---:|---:|---:|---:|
| Inherited Prior (`a001`–`a008`) | `a001`–`a008` | — | — | `2.038540 h` | — | — |
| Track A: `C02-03-R1` *(incl. FAIL-001)* | `a009` | 0.150 | 235.5850 s | `0.065440 h` | 0.0385 | 7.0179 |
| Track B: `C03-00` Metrology | `a010` | 0.100 | 0.0312 s | `0.000009 h` | 0.0341 | 7.5957 |
| Track B: `C03-01` `VESPER-01` | `a011` | 0.250 | 0.0156 s | `0.000004 h` | 0.0342 | 7.6014 |
| Track B: `C03-02` `CHLADNI-02` *(incl. Run 1 & 2)* | `a012` | 0.250 | 23.6094 s | `0.006558 h` | 0.0373 | 7.2346 |
| Track B: `C03-03` Matched Duel *(incl. FAIL-003 & 004)* | `a013` | 0.300 | 322.4062 s | `0.089557 h` | 0.0399 | 7.3928 |
| **Track B Subtotal** (`C03-00..03`) | `a010`–`a013` | **0.900** | **346.0624 s** | **`0.096128 h`** | **0.0399** | **7.2346** |
| **Commission 04 Total** (`Track A + B`) | `a009`–`a013` | **1.050** | **581.6474 s** | **`0.161569 h`** | **0.0399** | **7.0179** |
| **Cumulative `LG-C01`** (`a001`–`a013`) | `a001`–`a013` | **4.000** | — | **`2.200109 h`** | **0.0399** | **7.0179** |

- **Protected Remaining Reserve:** `4.00000 - 2.200109 = 1.799891 CPU core-hours` (`>> 0.91146 h` Commission 04 minimum preserved reserve).
- **Memory Caps Satisfied:** Max process RSS `0.0399 GiB <= 2.0 GiB`; minimum host free RAM `7.0179 GiB >= 2.5 GiB`.

---

## 8. ORRÆNIX Workbench R02 Registration Status

- `a009` (`C02-03-R1`): `VERIFIED` (`research:run:lg-c01:a009:9bda334e6c9765660ac382bb6317a4b41aee5f83e9ec489a4a617fedc5270b64`).
- `a010` (`C03-00`), `a011` (`C03-01`), `a012` (`C03-02`), `a013` (`C03-03` + Report): Registered via `manifests/workbench_helper.py` in Step 4 and verified with `verified: true` + `orraenix_record_current` readback; receipts stored in `results/commission04/workbench_registration_*.json`.

---

## 9. Disposition & Recommendations

- **Qualification:** **HOLD** (`proposed` evidence pending independent scientific review by Kitt, Luz, Pylara, and Pyrlar).
- **Substrates:** Neither architecture dominates universally. **`VESPER-01`** excels at directed bindings, surgical causal revision (`Causal Scar`), abstention under ambiguity, and calibrated thermal safety bounds (`HumbleThermalBelief`). **`CHLADNI-02`** exhibits natural short-horizon continuous damped wave memory (`Silent Witness`: `0.90` at `6.25 ms/trial`) and genuine quadratic superposition (`1.00` frozen 2-way parity), but struggles with discrete role asymmetry, 3-way parity extraction, sequential catastrophic interference, and ungrounded continuous rollout drift.
- **`C01-04` VELARI:** Remains **HOLD**; **`AMPHORA`:** Remains **SEALED**.
