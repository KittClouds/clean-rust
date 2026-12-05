# STAGE-0A2-PROPOSED-READINESS-PACKAGE · `fpi-00-frozen-plastic-interface-v02`

> **STATUS:** `DESIGN_ONLY — STAGE 0A.2 EXECUTION NOT AUTHORIZED (AWAITING SEPARATE OWNER:GO)`  
> **Substrate:** Frozen `LiquidAI/LFM3-1.7B-Base` ($\Delta\theta_{\text{LFM}} = 0$) | **Qualification:** **`HOLD`**

---

## 1. Verified Local Model & Runtime Preflight (No Weights Loaded)

| Asset | Local Path | Exact Bytes / SHA-256 | Verified in `0A.1` |
|---|---|---|---|
| `config.json` | `experiments\ff-lfm3-00\model\config.json` | `1,454 B` / `8c6ae8b8f6d88c87...46e1399d` | Metadata verified (`24 x 2048`) |
| `configuration_lfm3.py` | `experiments\ff-lfm3-00\model\configuration_lfm3.py` | `6,113 B` / `176cced35657aedf...c21508bc3a73b282e5` | Local module present |
| `modeling_lfm3.py` | `experiments\ff-lfm3-00\model\modeling_lfm3.py` | `42,359 B` / `e8cd5254ea99ce6b...38484885eeab` | Local module present |
| `lfm3_conv.py` | `experiments\ff-lfm3-00\model\lfm3_conv.py` | `8,532 B` / `80d4a985382a2277...748e4bb4` | Local module present |
| `tokenizer.json` | `experiments\ff-lfm3-00\model\tokenizer.json` | `17,908,635 B` / `7e226e34bface23c...8994db528c3701` | Local tokenizer present |
| `model.safetensors` | `experiments\ff-lfm3-00\model\model.safetensors` | `3,457,635,448 B` | `exists = true` (unloaded) |

**Exact Hook Contract (from `ff-lfm3-00/extractor.py`):**
- One-based `L14_conv` = 0-based `layers[13]` (`conv`), One-based `L15_global` = 0-based `layers[14]` (`full_attention`), `final_norm` = post-`layers[23]`.
- Execution discipline: `local_files_only=True`, `use_cache=False`, `batch_size=1`, `padding=False`, zero next-token generation, zero backbone gradients (`requires_grad=False`), restoring `cfg.layer_types = "conv"` shim cleanly against `transformers` `5.17`.

---

## 2. Proposed Compact Extraction & Sensor Qualification Plan (`0A.2`)

1. **Pilot Extraction Parity First:** Extract `32` `DEV_TRAIN` events twice (fixed seed/order vs batch=1 invariance check), verify deterministic SHA-256 `float32` feature cache, `NC_07` scaled L2 width parity (`Control_MM` / `Control_FF` vs `M`/`F` `<= 1e-4`), and measure exact `ms/event` + peak VRAM/RSS before scaling.
2. **Pre-Designated Compact `0A.2` Extraction Subset (`sizing_lock`):**
   - `48` counterfactual-complete worlds per active split (`2` `G4_JOINT_STRESS` seeds × `8` families × `CONTEXT_BOUND` × `DELAYED8` × `3` rotations = `3,072` events/split) across `DEV_TRAIN`, `DEV_TUNE`, and `DEV_SENSOR_TEST` (`9,216` total events; ~`5–7` min estimated GPU extraction vs full `196k` events), plus a matching `G0_LEGACY` small slice (`768` events) for historical comparison.
3. **Candidate Surfaces & Controls (`sensor-selection-v02.json`):**
   - `Sensor_M_final` (`2048`), `Sensor_F_final` (`2048`), `Sensor_MF_final` (`4096`)
   - `Sensor_L14F_L15Q` (`4096`), `Sensor_L15F_L15Q` (`4096`), `Sensor_L14Q_L15Q` (`4096`)
   - Matched-width scaled controls: `Control_MM_final`, `Control_FF_final`, `Control_L15QQ` (`1/sqrt(2)` scale or `2x` L2 penalty).
4. **Qualification & Firewall Gates:**
   - **Pre-Sensor Leakage (`NC_06`):** Query-only linear & MLP probes <= `0.40` BA (`upper 95% CI <= 0.45`).
   - **Observed vs Current Truth Separation:** Score visible-step (`step % 3 == 0`) observed-state acquisition (`>= 0.90` on context/entity/relation/observed_state) separately from latent current truth (`NO_OBS`/`UNKNOWN` not forced).
   - **Factor-Stratified Gates:** Held-out context term AND held-out entity term `>= 0.60` BA minimum (`target >= 0.75`).
   - **Single Primary Surface Selection:** Select composite (`MF`, `L14F+L15Q`, `L15F+Q`, `L14Q+L15Q`) ONLY if paired family-cluster CI beats BOTH constituent single-depth/position baselines AND matched-width `Control_*`. Select on `DEV_TUNE`, confirm **once** untouched on `DEV_SENSOR_TEST` (`stop & re-version if failed`).

---

## 3. Proposed Stage 0A.2 Resource Request (Pending Owner Model-Contact GO)

- **Compute Mode:** Single frozen `LiquidAI/LFM3-1.7B-Base` extraction process (`CUDA_VISIBLE_DEVICES` permitted ONLY if explicitly granted GPU budget under `Stage 0A.2 GO`, otherwise CPU fallback capped), max batch size `= 1`, zero downloads (`HF_HUB_OFFLINE=1`), immutable float32 per-event `.npy`/`.pt` cache written strictly to `D:\codex-runs\fpi-00-frozen-plastic-interface-v02\stage0a2_features\`.
- **Requested Owner Scope on Approval:** Authorize `Stage 0A.2` LFM3 local snapshot loading + feature extraction pilot -> stop/review or run compacted `DEV_TRAIN/TUNE/SENSOR_TEST` (`9,216` events) probe qualification (`QUAL`/`EVAL` remain locked).
