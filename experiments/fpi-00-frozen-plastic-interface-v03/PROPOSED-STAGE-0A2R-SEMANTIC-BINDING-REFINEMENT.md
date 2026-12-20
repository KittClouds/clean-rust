# PROPOSED-STAGE-0A2R-SEMANTIC-BINDING-REFINEMENT · `fpi-00-frozen-plastic-interface-v03`

> **STATUS:** `DESIGN_ONLY — STAGE 0A.2R EXECUTION NOT AUTHORIZED (AWAITING SEPARATE OWNER:GO)`  
> **Qualification Status:** **`HOLD`** | **Gate `00` Prerequisite:** Resource lifecycle (`R01`–`R04`) + `R03` numerical preservation (`<= 1e-12`).  
> **Scope Notice:** Gate `00` is purely an engineering & reproducibility prerequisite; `v02`'s unresolved `DEV_SENSOR_TEST` cross-template role-binding failure (`0.5000` on slash Template 3) remains unchanged until explicitly refined under a fresh Stage `0A.2R` authorization.

---

## 1. Scientific Diagnosis of the Unresolved `v02` Bottleneck

In `fpi-00-frozen-plastic-interface-v02`, `Sensor_L14Q_L15Q` passed **7/8** untouched confirmation axes (`observed_presence = 1.0000`, `observed_value = 0.9306`, `observed_value_or_noobs = 0.9437`, `relation_role = 1.0000`, `same_context = 0.7675`, `same_entity = 0.6875`, `same_address_key = 0.7817`), **yet failed `roleswap_binding` (`0.5000`, `95% CI [0.4167, 0.5833]`, `< 0.60` minimum)** when transferring zero-shot from `DEV_TRAIN` prose templates (`[0, 1]`) and `DEV_TUNE` prose Template `2` (`"Notice from {ctx}: {ent} now has..."`) to `DEV_SENSOR_TEST` slash-delimited Template `3` (`"Record {ctx}/{ent}: {rel} is {lbl}."`).

**Root Causes Established:**
1. **Observation-Span Exclusion:** `L14Q` and `L15Q` pool strictly over the `Query` clause (`{query}`), whereas swapped `(ctx, ent)` syntactic slots in `RoleSwap_G4` reside in the `Observation` prefix (`Observation: ...`). Unordered full-sequence mean pooling (`Sensor_M_final`) also fails completely (`0.3542`, random chance).
2. **Single-Syntax Over-Narrowing in Probe Fit:** `DEV_TRAIN` exposes only prose templates `0` & `1`, leaving linear boundaries tuned on `Query`-span attention spillover vulnerable to structural shifts in unseen syntax (`Template 3`), while `128`-unit MLPs memorize `~139` training strings (`0.4583` on `RoleSwap`, `0.7880` on `observed_value`).

---

## 2. Proposed Bounded Stage `0A.2R` Refinement Plan (Awaiting `OWNER:GO`)

1. **Preserve Untouched Partitions & Retired Holdouts:** Keep `DEV_SENSOR_TEST` retired as previously exposed in `v02`; allocate a **fresh disjoint unexposed `DEV_R_CONFIRM` lexicon/template split** (e.g., fresh non-overlapping `contexts`, `entities`, and new template IDs strictly inside `DEV`, keeping `DEV_BASELINE_TEST`, `QUAL`, and `EVAL` untouched!).
2. **Add Explicit Public Observation-Span Surface (Zero Oracle Labels):** Without using any oracle spans, define public span boundary `[obs_char_start, obs_char_end]` strictly from `Observation: ` prefix delimiters (falling back deterministically to zero or `[NO_OBS]` sentinel when `observation is None`), adding candidate frozen `L15_global` / `L14_conv` observation+query dual surfaces (`Sensor_L15O_L15Q`, `Sensor_L14O_L15O_L15Q`) alongside `Sensor_L14Q_L15Q` and matched-width `Control_*` baselines (`NC_07 <= 1e-4`).
3. **Syntax-Diverse `DEV_TRAIN` Role-Swap Training Contrastive Probes:** Expand ONLY `DEV_TRAIN` synthetic `RoleSwap_G4` syntax templates (e.g. balanced prose + compact record/colon syntax inside `DEV_TRAIN`'s disjoint lexicon) while holding `DEV_TUNE` (`Template 2`) and fresh `DEV_R_CONFIRM` lexicons/templates strictly disjoint.
4. **Enforce `R01`–`R04` Resource Boundaries Throughout:** Run all `0A.2R` probe qualification inside the Gate `00`-verified `R01`/`R02`/`R04` isolated lifecycle harness (`<= 2,048 MiB` simultaneous incremental process-tree RSS, `2` CPU threads, `0x4000`).
5. **Proposed Resource Request (Only Upon Explicit `OWNER:GO · Stage 0A.2R`):** Bounded RTX 3080 local extraction over fresh `DEV_R_CONFIRM` + `Observation`-span `DEV_TRAIN`/`DEV_TUNE` strings (`<= 600` unique `batch_size=1` forward passes, `HF_HUB_OFFLINE=1`, `<= 120 s` GPU wall), zero `LFM3` weight updates, zero `0A.3`/`QUAL`/`EVAL`.
