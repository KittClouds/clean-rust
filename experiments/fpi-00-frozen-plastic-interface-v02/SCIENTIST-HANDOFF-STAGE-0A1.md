# SCIENTIST-HANDOFF · `FPI-00 · Stage 0A.1 v02`

**Campaign:** `fpi-00-frozen-plastic-interface-v02` | **Stage:** `0A.1_COMPLETE` | **Qualification:** **`HOLD`**  
**Authorization Boundary:** Stage `0A.1` complete cleanly on CPU (`8.266 CPU s`, `192.73 MiB` incremental RSS). Stages **`0A.2`**, **`0A.3`**, **`0B`**, **`QUAL`**, and **`EVAL`** remain locked and unexecuted pending explicit Stage `0A.2` Owner `GO`.

---

## Key Stage 0A.1 Evidence & Audit Findings

1. **Zero Leakage Caught During Implementation:** An initial Stage `0A.1` dry run caught a real `opaque_event_id` collision because `cfg.feedback` (`IMMEDIATE` vs `DELAYED8`) had been omitted from the SHA-256 input string in [fpi_v02_world.py](file:///C:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v02/scripts/fpi_v02_world.py). Fixed immediately; full `196,608`-event generation then passed with `0` ID collisions and `0` cross-split `G3/G4` text collisions (`NC_11`).
2. **Independent Exact Truth Reference Verified (`100%` Parity):** Every single generated event across all `3,072` `DEV` worlds matched `independent_truth_oracle(cfg, step)` without accessing observation strings.
3. **Absolute Clock & Shortcut Removal (`NC_09` / `NC_05`):**
   - `E0_PRIMARY` strips `step`, `template_id`, `key_id`, `context_id`, `entity_id`, `relation_id`, and `observed_answer_index`, exposing only non-ordinal hashed `event_id` (`|rho| = 0.0630` vs step).
   - `G1_MARKER_CONTROL`, `G2_SCHEDULE_CONTROL`, and `G4_JOINT_STRESS` eliminate the legacy `step % 2` marker-entity correlation (`abs_diff = 0.0000` vs `1.0000` in `G0`/`G3`).
4. **Constrained vs Ideal State-Space Separation:** Enumerating all reachable states across `64`-event trajectories reveals **`3` (`GLOBAL_RULE`)** and **`9` (`CONTEXT_BOUND`)** distinct `8`-key configurations vs the `6,561` (`13`-bit) independent key bound — giving Stage `0B` an honest dual reference when interpreting state bytes.
5. **Short-Regime Criterion Eligibility (`NC_04`):** Exactly `228 / 1,056` (`DEV_TRAIN`) and `132 / 672` (`DEV_TUNE`/`SENSOR_TEST`/`BASELINE_TEST`) episodes (`RETURN`, `CYCLIC`, `TEMPORARY_RULE` under `CONTEXT_BOUND` where post-switch affected queries `< 8`) are marked `segment_criterion_ineligible`, cleanly separated from `censored_never_reached` (`132` in `TRAIN`; `84` each elsewhere).
6. **Proposed Next Package Ready:** See [STAGE-0A2-PROPOSED-READINESS-PACKAGE.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v02/STAGE-0A2-PROPOSED-READINESS-PACKAGE.md) (`DESIGN_ONLY` awaiting separate Stage `0A.2` Owner model-contact `GO`).
