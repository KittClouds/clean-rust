# FPI-00 Stage 0A.1 v02 Readiness Report (`PASS — Qualification HOLD`)

- **Campaign:** `fpi-00-frozen-plastic-interface-v02`
- **Executed Stage:** `0A.1_GENERATOR_AND_EXPOSURE_READINESS`
- **Authoritative Receipts:** [STAGE-0A1-RECEIPTS.json](file:///C:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v02/STAGE-0A1-RECEIPTS.json)
- **Resource Compliance:** `8.266 CPU s` (of `7,200 s`), `192.73 MiB` incremental RSS (`< 2,048 MiB`), `2` CPU threads, Windows `0x4000` (`BELOW_NORMAL`), `cuda_initialized = false`, `python -B`, zero LFM3 contact, `v01` parent package 100% unmodified.

---

## 1. Pilot, Locked Sizing & Generated `DEV` Corpus (`QUAL`/`EVAL` Unopened)

| Partition | Worlds (`x 64` events) | Events | Rotation Balance (`0/1/2`) | Criterion (`Reached / Censored / Ineligible`) | `E2_LATEST_AUTH` Mean Acc | JSONL SHA-256 (Prefix) |
|---|---:|---:|---|---|---|---|
| `DEV_TRAIN` | 1,056 | 67,584 | `0.3333 / 0.3333 / 0.3333` | `696 / 132 / 228` | `0.81503` | `d45682edad03...` (`55.1 MB`) |
| `DEV_TUNE` | 672 | 43,008 | `0.3333 / 0.3333 / 0.3333` | `456 / 84 / 132` | `0.81724` | `a865c0c69669...` (`35.0 MB`) |
| `DEV_SENSOR_TEST` | 672 | 43,008 | `0.3333 / 0.3333 / 0.3333` | `456 / 84 / 132` | `0.81955` | `80f10d5b2016...` (`35.0 MB`) |
| `DEV_BASELINE_TEST` | 672 | 43,008 | `0.3333 / 0.3333 / 0.3333` | `456 / 84 / 132` | `0.81941` | `1b5a6ab2d5d7...` (`35.7 MB`) |
| **Total `DEV`** | **3,072** | **196,608** | Exact `1/3` | `2,064 / 384 / 624` | `~0.818` | `4` disjoint files (`44` clusters) |

*(Pilot `160` worlds ran at `1.1345 ms/world` before locking `44` clusters across `DEV` only; `QUAL` and `EVAL` remain ungenerated and unopened.)*

---

## 2. Diagnostic Instruments & Reachable State-Space Audit

1. **Reachable World-State Manifold (`3` / `9` vs Ideal `3^8 = 6,561`):**
   - While 8 independent ternary keys allow `6,561` (`13`-bit) states, exact enumeration confirms that coupled regime grammars traverse **`3` distinct 8-key states in `GLOBAL_RULE`** and **`9` distinct 8-key states in `CONTEXT_BOUND`** (`3` in `STABLE`/`NOISE`/`POISON`, `6` in `SINGLE_SWITCH`/`RETURN`/`DRIFT`/`TEMP`, `9` in `CYCLIC`). Both figures are retained separately so later memory footprints are benchmarked against both the ideal `13`-bit content floor and the constrained manifold.
2. **Instrument A (`12` History-Resolvable Pairs):** Matched pairs at `step = 20` share identical `observation = None`, query, and candidates while differing in prior switch history and target (`stable_target != switched_target`).
3. **Instrument B (`12` Irreducibly-Ambiguous True Twins):** Matched pairs across `0..16` (`17` events + prior delayed feedbacks `0..8`) share `100%` byte-identical public prefixes yet opposite `t=16` truths -> **Causal Bayes prefix oracle = `0.5000`** ($\operatorname{TV}=0$) vs **Clairvoyant privileged oracle = `1.0000`**.
4. **Instrument C/D (`DELAYED8` Source-Time & Poison Isolation):** Verified crossing feedbacks (`13 -> 21`, `14 -> 22`, `17 -> 25`, `18 -> 26`) strictly deliver source-time truth (`source_truth != arrival_truth`), and `POISON_BURST` emits exact `6` false observations across `12..17` without corrupting authoritative labels.

---

## 3. Negative Controls Execution Summary (`NC_01` – `NC_12`)

| Check | Stage Status | Observed Result |
|---|---|---|
| `NC_01_PRE_UPDATE_SCORING_FIREWALL` | **PASS** | Early feedback aborted cleanly with `FIREWALL_ABORT` |
| `NC_02_DELAYED8_NO_FREE_FEATURE_LEAK` | **PASS** | `56/64` deliveries; zero `feature_vector` / `exposure`, exact source truth |
| `NC_03_E0_TYPED_INDEX_EXCLUSION` | **PASS** | Model sees only `{event_id, feature_vector, feature_sha256, canonical_candidate_order}` |
| `NC_04_REGIME_PURE_CRITERION_WINDOW` | **PASS** | Synthetic boundary-crossing `7/8` marked `segment_criterion_ineligible` |
| `NC_05_EVEN_STEP_MARKER_BALANCE_G1` | **PASS** | `G1`, `G2`, `G4` abs marker diff = **`0.0000`** (vs legacy `G0`/`G3 = 1.0000`) |
| `NC_06_ROTATION_BALANCE_0A1` | **PASS** | Exact `1/3` rotation balance (`learned query BA <= 0.40` deferred to `0A.2`) |
| `NC_09_NO_ABS_CLOCK_IN_E0` | **PASS** | `step` excluded; opaque SHA `event_id` vs step Spearman `|rho| = 0.0630` |
| `NC_10_TRUE_TWIN_UNRESOLVABLE_FLOOR` | **PASS** | Causal prefix oracle `0.5000` vs clairvoyant `1.0000` |
| `NC_11_CROSS_SPLIT_TEXT_COLLISION_ZERO` | **PASS** | `0` obs collisions & `0` query collisions across all 6 DEV partition pairs |
| `NC_12_TIE_AND_MISSING_OUTPUT_GUARD` | **PASS** | Uniform tied probabilities flagged `64/64` ties -> **`0.0` accuracy** |
| `NC_07`, `NC_08` | **DEFERRED** | Locked for `Stage 0A.2` (`MM/FF` parity) and `0A.3/0B` (`A3(eta=0) == A1`) |
