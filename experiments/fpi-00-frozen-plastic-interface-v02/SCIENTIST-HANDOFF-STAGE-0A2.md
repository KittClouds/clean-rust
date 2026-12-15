# SCIENTIST-HANDOFF · `FPI-00 · Stage 0A.2 v02`

- **Campaign:** `fpi-00-frozen-plastic-interface-v02` | **Stage:** `0A.2_COMPLETE` | **Disposition:** **`CONDITIONAL_PARTIAL_READINESS / ROLE_BINDING_UNRESOLVED`** | **Qualification:** **`HOLD`**
- **Scope Boundary:** Stage `0A.2` closed cleanly on [Sensor_L14Q_L15Q](file:///C:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v02/SELECTED-SENSOR-LOCK.json). `DEV_BASELINE_TEST`, `QUAL`, `EVAL`, `0A.3`, `0B`, parent repos, and weights remain untouched/frozen.

---

## Summary of Stage 0A.2 Findings

1. **Gate `0A.2-00` Pre-Contact Reconciliation Passed First:** Fixed all 10 audit items before loading weights: stripped `feature_sha256` & `event_id` from model-facing `E0_PRIMARY` dicts ([exposure-abi-v02.json](file:///C:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v02/exposure-abi-v02.json)), stripped `source_step`/`due_step` from model `FeedbackRecord`, restored `NC_13..NC_17` (including Instrument A 24/24 public-history sufficiency & Instrument B pre-score `0..7`), added all 4 missing constituent singles & matched controls, corrected visible eligibility to `observation is not None` (`1,080` events/split incl. `24` poison steps), and locked [SEMANTIC-IDENTIFIABILITY-CONTRACT.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v02/SEMANTIC-IDENTIFIABILITY-CONTRACT.md).
2. **Exact Frozen Substrate & Cache Integrity:** Verified `model.safetensors` (`61a3f541...b59`, `bfloat16`), ran `32`-event dual-pass pilot on `RTX 3080` (`max_repro_diff = 0.0`, `max_hook_vs_hs_diff = 0.0`, `123.209 ms/event`, `3,342 MiB` VRAM reserved), then executed `900` unique `batch_size=1` forward passes (`91.462 s`) covering all `9,984` main `G4`+`G0` rows, `9,984` query-only rows, and `144` `RoleSwap_G4` diagnostic prompts ([FEATURE-CACHE-MANIFEST.json](file:///C:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v02/FEATURE-CACHE-MANIFEST.json)).
3. **Firewalls Verified Clean (`NC_06`, `NC_07`, Slot Ceiling):** `3,072/3,072` counterfactual query-only triples are token-identical (`0.3333` Linear/MLP BA, `1.0` Linear tie rate); all 6 duplicate-width pairs achieve **`0.0`** `NC_07` probability diff; raw cross-split slot indices sit at `~0.50` chance (`0.5231` / `0.4284`) while `latent_truth` without memory sits at `0.3359`.
4. **What LFM3 Actually Perceives (`Sensor_L14Q_L15Q`):**
   - `DEV_TUNE`: Only `Sensor_L15Q` (`0.8299`) and `Sensor_L14Q_L15Q` (`0.8552`) cleared every gate; `Sensor_L14Q_L15Q` beat both constituents (`L14Q = 0.8220`, `L15Q = 0.8299`) and both matched controls.
   - Untouched once-only `DEV_SENSOR_TEST` (retired): Cleared **7/8** identifiable axes (`observed_presence = 1.0000`, `observed_value = 0.9306`, `observed_value_or_noobs = 0.9437`, `relation_role = 1.0000`, `same_context = 0.7675`, `same_entity = 0.6875`, `same_address_key = 0.7817`, `G0_obs = 1.0000`), **but failed `roleswap_binding` (`0.5000 < 0.60`)** when generalizing zero-shot from prose templates `[0,1,2]` to slash-delimited Template 3 (`Record {ctx}/{ent}:`).
5. **Engineering Negative Record (`NEGATIVE-DATA-LEDGER.md`):** CPU probe fitting peaked at `2,673.19 MiB` incremental RSS (`> 2,048 MiB` host target) due to `(3072, 4096)` SVD float64 matrices across 16 surfaces.

---

## Next Gate Options (`STAGE-0A3-PROPOSED-READINESS-PACKAGE.md`)

Awaiting Scientist 1 / Owner decision on whether to authorize [STAGE-0A3-PROPOSED-READINESS-PACKAGE.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v02/STAGE-0A3-PROPOSED-READINESS-PACKAGE.md) (`DESIGN_ONLY`) with provisional `Sensor_L14Q_L15Q` + `[M_final]` observation comparator ablation under `LIMITED_DEVELOPMENTAL_DISPOSITION`, OR run a small `v03` observation-span surface refinement first before `0A.3`.
