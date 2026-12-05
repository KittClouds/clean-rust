# CPU-REPLAY-VERIFICATION-REPORT · `FPI-00 · Stage 0A.2`

- **Campaign:** `fpi-00-frozen-plastic-interface-v02` | **Qualification:** **`HOLD`**
- **Scope:** Exposed-population clean-host CPU reproducibility & allocation bottleneck diagnostic ([fpi_v02_sensor_eval.py](file:///C:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v02/scripts/fpi_v02_sensor_eval.py) re-executed **100% unchanged**, `sha256: 94e0088cbe3bed82bab5ca29c1b210ac68368215e016a1452ad5d8bd1eb8ee80`, via [run_stage0a2_cpu_replay.py](file:///C:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v02/scripts/run_stage0a2_cpu_replay.py)).
- **Boundary Compliance:** CPU only (`CUDA_VISIBLE_DEVICES = "-1"`, `2` threads, `BELOW_NORMAL_PRIORITY_CLASS = 0x4000`, serialized), immutable Stage `0A.2` feature cache reused (`sha256: bca26c6a...42c`), zero LFM3 weight loads, zero GPU usage, zero v03/0A.3 execution. All original execution files preserved bit-identically (`SHA-256` verified against [stage0a2_original_backup](file:///D:/codex-runs/fpi-00-frozen-plastic-interface-v02/stage0a2_original_backup)).

---

## 1. Original vs Clean-Host Replay Comparison

| Measurement | Original Run (`task-1846`) | Clean-Host Replay (`task-1899`) | Notes / Delta |
|---|---:|---:|---|
| **Pre-Run Host RAM Available** | `~4,468 MiB` *(measured post-run end)* | **`14,915.65 MiB`** (`14,661.44 MiB` at script start) | Chrome closed cleanly (`54%` RAM load vs constrained host) |
| **Post-Run Host RAM Available** | `4,467.65 MiB` | **`13,582.62 MiB`** | Well above `2,048 MiB` floor throughout (`min observed = 12,130.73 MiB`) |
| **System Commit (Pre → Peak/End)** | *Not captured pre-run* | `53,323.85 → 57,065.73 → 56,033.41 MiB` (`limit 77,709.5 MiB`, `68.62%` start) | Healthy commit margin throughout |
| **Pre-Run CPU Utilization** | *Not captured* | `42.45%` (`1.5 s` `GetSystemTimes`, `384` procs) | Clean host baseline |
| **Start Process RSS** | `477.82 MiB` | **`476.20 MiB`** | Virtually identical baseline |
| **Total Peak RSS (`PeakWorkingSet`)** | `3,151.01 MiB` | **`3,185.13 MiB`** | `+34.12 MiB` (`+1.08%`, physical working set wasn't trimmed by RAM pressure) |
| **Incremental Peak RSS** | `2,673.19 MiB` | **`2,708.93 MiB`** | **Both exceed `2,048 MiB` target** cleanly (~`+660 MiB` over target) |
| **Private Memory (`PrivateUsage` / `PeakPagefile`)** | *Not captured separately* | `887.03` start → `3,088.11 MiB` pre-confirm → **`3,779.56 MiB` `PeakPagefile`** (`1,895.46 MiB` end) | Drops back to `850.42 MiB` inc RSS after `main()` returns |
| **Wall-Clock Time (`<= 1,800 s`)** | `1,667.129 s` | **`1,200.980 s`** | **`-466.15 s` (`28.0%` faster)** on uncontended clean host |
| **CPU Time (`<= 7,200 s`)** | `2,511.891 s` | **`2,333.344 s`** | `-178.55 s` (`7.1%` lower CPU overhead) |
| **Solver Workspace Max `Xu` Shape** | `[3072, 4096]` (`float64`) | **`[3072, 4096]` (`float64`)** | Plus `16 × 12` probe objects retained across surfaces |

---

## 2. Numerical & Scientific Parity (Bit-Exact Reproducibility)

All metrics between `stage0a2_eval_summary.json` (original) and `stage0a2_eval_summary.replay.json` + `SENSOR-TRAINING-AND-SELECTION-LEDGER.replay.jsonl`:

| Comparison Axis | Max Absolute Difference | Verdict |
|---|---:|---|
| Selected Sensor & Gate Outcome | `Sensor_L14Q_L15Q`, `confirm_ok = False` | **Exact Match** |
| `NC_07` Width-Parity (`6` controls × `2` forms) | **`0.0`** | **Exact Match** |
| `NC_06` Query-Only (`16` surfaces, Linear & MLP) | **`0.0`** | **Exact Match** |
| `DEV_TUNE` Mean ID BA & Per-Task BA (`16 × 12`, Linear & MLP) | **`0.0`** | **Exact Match** |
| `DEV_SENSOR_TEST` Confirmation (Linear & MLP) | **`0.0`** | **Exact Match** |
| `SENSOR-TRAINING-AND-SELECTION-LEDGER.jsonl` (`61,098 B`) | Byte-for-byte identical (`True`) | **Bit-Exact** |

---

## 3. Per-Surface Resource Timeline & Root-Cause Allocation Bottleneck

| Milestone | Wall (s) | CPU (s) | RSS (MiB) | Inc Peak RSS (MiB) | Cur Inc RSS (MiB) | Private (MiB) | Peak Pagefile (MiB) | Host Avail (MiB) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `NC_07_START` | `1.884` | `0.281` | `511.39` | `35.19` | `35.19` | `922.85` | `922.85` | `14,628.83` |
| `START_Sensor_M_final` | `22.410` | `35.844` | `1,125.02` | `845.49` | `648.82` | `1,570.71` | `1,767.43` | `13,602.44` |
| `END_Sensor_M_final` | `87.695` | `160.547` | `1,532.26` | `1,152.07` | `1,056.06` | `2,005.37` | `2,101.61` | `13,555.31` |
| `END_Sensor_L15Q` (end of 2048-dim singles) | `395.507` | `766.797` | `1,651.41` | `1,281.84` | `1,175.21` | `2,151.48` | `2,248.16` | `14,000.05` |
| `END_Sensor_MF_final` (1st 4096-dim) | `479.756` | `931.438` | `1,978.72` | `1,711.67` | `1,502.52` | `2,520.73` | `2,711.03` | `12,892.36` |
| `END_Sensor_L14F_L15Q` | `568.908` | `1,104.781` | `2,060.33` | `1,794.85` | `1,584.13` | `2,585.46` | `2,777.62` | `12,508.02` |
| `END_Sensor_L15F_L15Q` | `650.856` | `1,264.000` | `2,116.15` | `1,850.59` | `1,639.95` | `2,648.88` | `2,841.05` | `13,016.17` |
| `END_Sensor_L14Q_L15Q` | `724.794` | `1,407.875` | `2,164.01` | `1,898.63` | `1,687.81` | `2,711.22` | `2,903.63` | `12,130.73` |
| `END_Control_FF_final` | `891.437` | `1,732.719` | `2,279.38` | `2,013.69` | `1,803.18` | `2,838.01` | `3,030.05` | `13,476.11` |
| **`END_Control_L14F_L14F`** *(crossed 2,048)* | **`979.886`** | `1,906.156` | `2,337.89` | **`2,071.74`** | `1,861.69` | `2,905.30` | `3,097.96` | `12,688.05` |
| `END_Control_L15Q_L15Q` | `1,194.855` | `2,323.156` | `2,490.23` | `2,224.90` | `2,014.03` | `3,088.11` | `3,280.09` | `12,726.67` |
| `END_REPLAY` *(post `DEV_SENSOR_TEST`)* | `1,200.980` | `2,333.344` | `1,326.62` | **`2,708.93`** | `850.42` | `1,895.46` | **`3,779.56`** | `13,582.62` |

### Pinpointed Allocation Bottlenecks (No Guesswork Required)
1. **Cumulative Non-Freed Probe Retention (`+55–65 MiB` per `4096`-dim surface):** All 6 single-width `2048`-dim surfaces stayed well under target (`1,281.84 MiB` peak inc RSS). However, `tune_scores[surf_name]["tasks"]` retained every fitted `lin_probe` (`float64` `mean/std/w`) and `mlp_probe` (`PyTorch Linear(4096, 128)`) across ALL `16 × 12 = 192` fits, monotonically inflating live RSS from `1,175 → 2,014 MiB` and crossing the `2,048 MiB` incremental RSS target at `END_Control_L14F_L14F`.
2. **Final `6.1 s` Concurrent Array Spike (`+484 MiB` Peak RSS / `+499 MiB` Peak Pagefile):** At `START_CONFIRM_SENSOR_TEST` (`1,194.855 s`), holding `X_tr_w`, `X_te_w`, `Xa_te`, `Xb_te`, `Xp_te_w`, `Xq_tr_w`, and `Xq_te_w` simultaneously inside `main()` on top of the `2,490 MiB` accumulated probe cache spiked `PeakWorkingSet` from `2,701.10 MiB` → **`3,185.13 MiB`** (`inc_peak_rss = 2,708.93 MiB`, `PeakPagefile = 3,779.56 MiB`) before dropping cleanly back to `850.42 MiB` inc RSS upon exit.
3. **Remedy for Future `0A.3+` Runs:** Delete non-selected surface probe dicts immediately after recording metrics (`~-1,000 MiB`), and cast/free transient `(N, 4096)` arrays per task instead of retaining 7 concurrent test matrices (`< 900 MiB` expected peak inc RSS).
