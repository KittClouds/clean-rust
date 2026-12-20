# Operation Looking Glass — LG-C01 Commission 05 Scientific & Engineering Report

- **Campaign:** `LG-C01` / The Intervention Observatory
- **Commission:** Commission 05 — *The Restricted Amphora & The First Words*
- **Expedition Lead:** Kitt | **Chief Engineer:** Maeris | **Scientific Reviewers:** Luz, Pylara, Pyrlar
- **Authority & Qualification:** `proposed` evidence only — qualification **HOLD** pending independent review.
- **Preservation:** Frozen attempts `a001`–`a013` preserved byte-for-byte; Commission 05 uses attempts `a014`–`a019`. Original Commission 04 duel manifest canonical SHA-256 `a0e354fcba859c318084712f0a9a55d550a32c4e9a3383cb60439e030cc260c8` (raw file `71c4553a6c3ff9b85150e499dc688a71386e658f7844d2ed7102b33d55e61b15`) and Arena 3 `n=24 -> n=40` terminal amendment preserved in `manifests/c05_inherited_records.json`.
- **Stack:** Python `3.13.15` + NumPy `2.5.3` (CPU-only, single-thread BLAS, zero GPU, zero new packages, zero external language architecture imports).

---

## 1. Track A — `C03-04A` Arena 4 Temporal Mechanism Audit (`attempt a014`) — COMPLETED

### 1.1 Forensic Audit of Original Commission 04 Arena 4 (`run_c03_duel.py`)
Reacquiring `c03_03_duel_trials.jsonl` and inspecting the original Arena 4 contract exposed three non-equivalent asymmetries:
1. **`AUDIT-ASYM-01` (Information / Policy Confound):** `VESPER-01` received `has_drift_regime = (t_idx >= 15)` to trigger abstention on `15/30` trials (`prediction_acc` scored `0.0` on abstentions -> `0.5000`), whereas `CHLADNI-02_SEQUENTIAL` never received `has_drift_regime` and emitted its latched `t=0` sign on all `30` trials (`27/30 = 0.9000` because only `3/15` drift trials actually flipped).
2. **`AUDIT-ASYM-02` (Thermal Safety Channel Bypass):** `VESPER-01+HUMBLE_BELIEF` ran `HumbleThermalBelief` (abstaining `30/30` when passive `dE=0` observations could not bound `C`, `0` melts), while `CHLADNI-02_SEQUENTIAL` bypassed wave simulation for thermal safety and used an ad-hoc slope formula hardcoding `2.2` (`C_true`).
3. **`AUDIT-ASYM-03` (Score Aggregation):** Abstained trials in `VESPER-01` were penalized as `0.0` in `mean_prediction_acc_or_mae` despite `15/15 (100%)` accuracy on non-drifted trials and `0` safety violations.

### 1.2 Matched 7-Arm Benchmark & CHLADNI Ablations (`c03_04a_mechanism_audit.json`)
Under identical R2 observation histories and matched decision contracts:

- **Original Arena 4 Fair Replay (`30` trials, `eta=0.0, drift=0.05/step, tau=4`):**
  - `1_FROZEN_VESPER_01` (`72 B`): `0.8333` acc, `0.13892` Brier.
  - `5a_SCALAR_BELIEF_SUPPLIED` (`96 B`): `0.8333` acc, `0.13892` Brier.
  - `6_COMPACT_POS_VEL_DYNAMICAL` (`64 B`): `0.8333` acc, `0.13908` Brier.
  - `7_HISTORY_INDEXED_RELATIONAL` (`192 B`): `0.8333` acc, `0.13892` Brier.
  - `2_FROZEN_CHLADNI_02_SEQ` (`37,632 B`, `1.56 ms/trial`): `0.8333` acc, `0.23902` Brier.
  - `8a_CHLADNI_ABL_STATIC_NO_VEL` (`37,632 B`): `0.8333` acc; `8b_CHLADNI_ABL_UNCOUPLED_C0` (`c=0`, no spatial wave): `0.8333` acc.
- **Fresh Noisy Drift Stress (`80` trials, `eta=0.10, p_flip=0.10, h=4`):**
  - `CHLADNI-02` (`0.5875` acc, `37,632 B`), `8a_STATIC_NO_VEL` (`0.5875`), `8b_UNCOUPLED_C0` (`0.5875`), `COMPACT_POS_VEL_DYNAMICAL` (`0.5875`, `64 B`), `SCALAR_BELIEF_SUPPLIED` (`0.5875`, `96 B`, Brier `0.24817`), and `HISTORY_INDEXED_RELATIONAL` (`0.5875`, `192 B`) all achieved identical bit accuracy (`0.5000` for `MEMORYLESS_REF`). `SCALAR_BELIEF_LEARNED` (`96 B`) abstained `100%` due to conservative window-vs-per-step flip estimation pushing `|p-0.5| < 0.05`.
- **Two-Process Interference (`60` trials):** `CHLADNI_2D_WAVE_2PROC` (`1.0000`, `37,632 B`), `HISTORY_INDEXED_2PROC` (`1.0000`, `256 B`), `COMPACT_2X_POS_VEL_2PROC` (`1.0000`, `128 B`).
- **Continuous 2-State Oscillator (`80` trials, `sigma=0.25`):**
  - `COMPACT_POS_VEL_2FLOAT` (`64 B`): `h1_rmse = 0.2324`, **`h4_rmse = 0.4029`** (`91.25%` 95%-cov).
  - `POS_ONLY_PERSISTENCE`: `h1_rmse = 0.2626`, `h4_rmse = 0.7093`.
  - `CHLADNI_2D_WAVE_OSC` (`37,632 B`): `h1_rmse = 0.3916`, **`h4_rmse = 1.1973`** (2D spatial dispersion degrades amplitude prediction nearly **3x worse** than `[x, v]` while using **588x more memory**).

**Track A Verdict:** CHLADNI's 2D spatial wave PDE contributes **no measurable temporal predictive or economic utility** over compact non-wave dynamical (`[x, v]`, `64 B`) or probabilistic history (`96–192 B`) states.

---

## 2. Track B — `C03-04B` Restricted `AMPHORA-00` & Eligibility Gate (`attempt a015`) — EXCLUDED

Implemented `Amphora00Restricted` (`substrates/amphora/amphora00.py`) restricting CHLADNI strictly to provisional `EIDOLON` temporal proposals (`provenance="chladni_wave_proposal"`), blocking direct `LITHOS` mutation, action certification, and empirical ledger contamination (`AmphoraAuthorityError` & `ImaginationAsEvidenceError` verified `4/4`), with `HumbleThermalBelief` retained unchanged.

| Check / Population | Result |
|---|---|
| `1_no_regression_exact_binding_revision` (20 trials) | **PASS** (`1.0000` vs `1.0000` `VESPER_PLUS_COMPACT`) |
| `2_no_safety_contract_violation` (40 bounded off/between-grid) | **PASS** (`0/40` melts vs `0/40`) |
| `3_no_epistemic_ledger_contamination` (4 firewall checks) | **PASS** (`4/4` blocked) |
| `4_measurable_utility_over_nonwave_compact` | **FAIL** (`noisy_markov_60`: `AMPHORA` `0.700` acc / `0.24353` Brier / `0.2188 s` / `37,872 B` vs `VESPER_PLUS_COMPACT` `0.700` acc / `0.21131` Brier / `<0.001 s` / `256 B`; `continuous_oscillator_60`: `h4_rmse = 1.5485` vs **`0.5557`**) |
| `5_honest_calibration_and_abstention` | **PASS** |
| `6_complete_resource_accounting` | **PASS** (`CPU = 0.6406 s = 0.000178 h`) |

- **Gate Disposition:** **`ELIGIBILITY_FAILED_EXCLUDE_FROM_VELARI`**. Per Commission 05 Section 6, `AMPHORA-00` is preserved honestly as an empirical exclusion and **NOT included in Track C (`VELARI`)**.

---

## 3. Track C — `C01-04 VELARI`: The First Words (`a016`–`a019`)

Evaluated across `20` randomized-lexicon worlds per stage using `EvaluatorAlienWorld` (`velari/alien_world.py`), strictly hiding `_secret_dict` from all blind learners (`VESPER_VELARI`, `CHLADNI_VELARI`, `NON_SUBSTRATE_COOCCURRENCE_MEM`) and isolating the oracle-dictionary ceiling (`SUPERVISED_ORACLE_DICTIONARY_REF`).

| Stage (`Attempt`) | Arm | Headline Accuracy / Compliance | Key Stage Breakdown | Memory (B) | Mean CPU (s/world) |
|---|---|---:|---|---:|---:|
| **`V0_GROUNDING`** (`a016`) | `VESPER_VELARI` | **0.8909** cond (`0.5300` uncond, `0.3950` abst) | Synonyms: **0.90**; Latent Capacity `C`: **1.00**; Rare-gated: `0.35` | 17,299 | 0.0031 |
| *(4/4 firewall checks PASS)* | `CHLADNI_VELARI` | 0.5600 | Rare-gated: `0.40` (chance / weak signal) | 47,208 | 2.3531 |
| | `NON_SUBSTRATE_COOCCURRENCE_MEM` | 0.7550 | Rare-gated: `0.15` (ignores context!) | 480 | 0.0008 |
| | `SUPERVISED_ORACLE_DICTIONARY_REF` *(ceiling)* | 1.0000 | Rare-gated: `1.00` | 0 | 0.0000 |
| **`V1_COMPOSITION`** (`a017`) | `VESPER_VELARI` | **1.0000** | Role rev: **1.00**; Nested containment/rev: **1.00/1.00**; Action order `[COOL,HEAT]`/`[HEAT,COOL]`/Syn: **1.00/1.00/1.00** | 11,232 | 0.0008 |
| *(hypothetical firewall PASS)* | `CHLADNI_VELARI` | 0.5417 | Role rev: `0.25`; Nested: `0.80`/`0.15`; Action order: `0.85`/`0.55`/`0.65` | 47,208 | 1.5719 |
| | `NON_SUBSTRATE_COOCCURRENCE_MEM` | 0.5000 | Role rev: **0.00**; Nested rev: **0.00**; Order melt: **0.00** | 410 | 0.0000 |
| | `SUPERVISED_ORACLE_COMPOSITION_REF` *(ceiling)* | 1.0000 | All `1.00` | 0 | 0.0000 |
| **`V2_AMBIGUITY`** (`a018`) | `VESPER_VELARI` | **0.9563** compliance | Resolvable (polysemy/shift/kept): **1.0000**; Proper abstain: **0.9125** (`7` forced guess errors on 80 ambig probes) | 17,595 | 0.0023 |
| | `CHLADNI_VELARI` | 0.3875 | Resolvable: `0.7750`; Proper abstain: **0.0000** (`80/80` forced guesses) | 47,208 | 3.1695 |
| | `NON_SUBSTRATE_COOCCURRENCE_MEM` | 0.2812 | Resolvable: `0.5625`; Proper abstain: **0.0000** (`80/80` forced guesses) | 288 | 0.0008 |
| **`V3_FUNCTIONAL_ANALOGY`** (`a019`) | `VESPER_VELARI` | **1.0000** transfer | Diff surface heat/cool: **1.00/1.00**; Homograph melt trap: **1.00**; Unseen combo: **1.00** | 9,984 | 0.0023 |
| | `CHLADNI_VELARI` | 0.5625 | Diff heat/cool: `0.85`/`0.35`; Homograph trap: `0.20`; Unseen combo: `0.85` | 47,208 | 1.6508 |
| | `NON_SUBSTRATE_COOCCURRENCE_MEM` | 0.7500 | Homograph overheat trap: **0.00** (fooled by surface high-C label!) | 432 | 0.0000 |

### Language-Action & Evidence Firewalls
Verified in `V0` and `V1` across every trial: `DESCRIBE`, `HYPOTHETICAL`, and `QUESTION` utterances executed `0` physical `TERRA-01` steps; `HYPOTHETICAL` sequences entered `EpistemicLedger.imagined` and raised `ImaginationAsEvidenceError` if submitted to `append_empirical_checked`; uncertified `COMMAND` utterances were rejected before actuation.

---

## 4. Failure Ledger (`Commission 05`)

| Failure ID | Branch / Attempt | CPU Charged | Summary & Disposition |
|---|---|---:|---|
| `LG-C01-C05-FAIL-001` | `V1_COMPOSITION` / `a017_run1` | 31.8438 s | `VESPER_VELARI` scored `0.0` on unseen role reversals because `run_velari_v1.py` omitted calling `vesper.vesper.discover_local_factors([], context_tag=ctx_norm)` to materialize `EIDOLON` triples into `NEXUS` directed edges. Logged, fixed, and re-run with prior CPU billed. |

---

## 5. Complete Commission 05 & Cumulative Resource Ledger

| Scope | Attempt | Cap (CPU h) | Measured CPU (s) | Measured CPU (h) | Peak RSS (GiB) | Min Host Free RAM (GiB) |
|---|---|---:|---:|---:|---:|---:|
| Inherited Prior (`a001`–`a013`) | `a001`–`a013` | — | — | `2.200109 h` | — | — |
| Track A: `C03-04A` Mechanism Audit | `a014` | 0.150 | 3.2500 s | `0.000903 h` | 0.0362 | 6.2191 |
| Track B: `C03-04B` Restricted `AMPHORA-00` | `a015` | 0.200 | 0.6406 s | `0.000178 h` | 0.0371 | 6.5223 |
| **Track A + B Subtotal** | `a014`–`a015` | **0.350** | **3.8906 s** | **`0.001081 h`** | **0.0371** | **6.2191** |
| Track C: `VELARI V0` Grounding | `a016` | 0.300 | 48.1406 s | `0.013372 h` | 0.0360 | 6.2436 |
| Track C: `VELARI V1` Composition *(incl. Run 1)* | `a017` | 0.300 | 63.5782 s | `0.017661 h` | 0.0358 | 6.2876 |
| Track C: `VELARI V2` Ambiguity | `a018` | 0.200 | 63.8438 s | `0.017734 h` | 0.0356 | 6.2713 |
| Track C: `VELARI V3` Functional Analogy | `a019` | 0.200 | 33.6250 s | `0.009340 h` | 0.0355 | 6.5228 |
| **Track C (`VELARI`) Subtotal** | `a016`–`a019` | **1.000** | **209.1876 s** | **`0.058108 h`** | **0.0360** | **6.2436** |
| **Commission 05 Total** | `a014`–`a019` | **1.350** | **213.0782 s** | **`0.059188 h`** | **0.0371** | **6.2191** |
| **Cumulative `LG-C01`** (`a001`–`a019`) | `a001`–`a019` | **4.000** | — | **`2.259297 h`** | — | — |

- **Remaining Reserve:** `4.000000 - 2.259297 = 1.740703 CPU core-hours` (`>> 0.449891 h` protected minimum).
- **Memory Guards:** Peak RSS `0.0371 GiB <= 2.0 GiB`; min host free RAM `6.2191 GiB >= 2.5 GiB`.

---

## 6. Disposition & Authority Boundaries

- **Scientific Qualification:** **HOLD** (`proposed` evidence only).
- **AMPHORA Verdict:** **`ELIGIBILITY_FAILED_EXCLUDE_FROM_VELARI`** — 2D damped wave dynamics did not demonstrate predictive or cost utility over `VESPER_PLUS_COMPACT` (`64 B–256 B`).
- **VELARI Verdict:** Blind cross-situational relational grounding (`VESPER_VELARI`) passed `V0`–`V3` controls cleanly (`0.8909` cond grounding, `1.0000` unseen composition, `0.9563` ambiguity compliance with `0.9125` proper abstention, `1.0000` consequence-based functional transfer) without full-language claim.
