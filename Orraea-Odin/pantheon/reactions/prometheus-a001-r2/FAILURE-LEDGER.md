# FAILURE-LEDGER · PANTHEON-PROMETHEUS-a001-R2

**Campaign:** `prometheus-a001-r2` · **Qualification:** `HOLD`  
Every failure, invalidated attempt, negative result, and unresolved boundary is preserved without omission.

---

## 1. Preserved Invalidated Attempt (`a001` — Registered as `failed` in ORRÆNIX R02)
- **Archive:** `attempts/attempt1-invalid/` (`ATTEMPT1-FAILURE-RECEIPT.json`, `WORKBENCH-RECEIPT-ATTEMPT1-INVALID.json`)
- **R02 Run Key:** `research:run:ginger-kitsune-odin-lab-v01:prometheus-a001-r2-a001:6e6826438ed9f5976a1c` (`verified=true`, `rev_match=true`, `status=failed`)
- **Root Defects Discovered by Post-Run Adversarial Inspection:**
  1. **Phase I/II Habitat Stride Aliasing (CRITICAL):** `worker_eval_loop` used `hab_i = (round*7 + w*3) & 15` with `span = 48` (Phase I) and `span = 160` (Phase II). Because `gcd(48, 16) = gcd(160, 16) = 16`, each Phase I/II config visited only **4 of 16 habitats**, skewing dev accuracy (`98.30%`) vs holdout (`93.53%`). Repaired in `a002` with `cycle := round / u64(span); hab_i := int((cycle + w*3) & 15)` + `PF16` `cov16=true` guard (`a002` dev vs holdout parity `<= 0.02%` across all 12 specimens!).
  2. **`H07` Slow-Switch Autocorrelation Confound:** 32/24-tick switching allowed single-observer + 1-tick causal feedback (`Obs_A_Removed = 80.64%`) to partially track the unobserved bit. Repaired in `a002` to 8-tick independent random blocks offset by 4 ticks + unowned-bit decoys (`Obs_A_Removed = 60.46%` vs dual `85.91%`, `+25.45%`!).
  3. **`H09` Stationary Outage Confound:** Outages fell outside regime shifts (`WALSHVEIL_Alone = 100%`). Repaired in `a002` by placing regime shifts *inside* both outage windows (`+11.1%..+15.4%` dual gain!).
  4. **`H08` One-Sided Corruption Asymmetry:** Only Observer B was corrupted. Repaired in `a002` to symmetric Window-1 B corruption / Window-2 A corruption (`+13.38%` dual gain over both single observers!).
  5. **Synchronous `Fence` Epoch Sync:** `sender.cur_epoch` updated on the same tick as `Fence`, giving `0` live reactor `epoch_rejects`. Repaired in `a002` with 1-tick remote control propagation (`6,075,511` real live `epoch_rejects`!).

## 2. Negative Scientific Results & Failure Modes in Completed Attempt `a002`

| ID | Negative Result / Failure Mode | Quantitative Witness | Diagnosis & Scientific Lesson |
|---|---|---|---|
| **NR01** | **Naive `R05 Adaptive QUIESCE` Hurts Complementary Tasks (`H07`)** | `Spec 5` Holdout `H07 = 67.53%` vs `Static_Topology = 84.94%` (**`-17.41%`**); overall `93.85%` vs `95.00%` (`-1.15%`), despite saving `-5.85%` wire bytes (`-24.61%` on `H08`). | Triggering `QUIESCE` on raw inter-observer class disagreement (`a_cls != b_cls`) conflates **complementary observers** with **adversarial observers**. |
| **NR02** | **`C2_EventOnly` Strictly Dominated by `C1_SampleHold`** | Dev `C2 = 88.12%` (`3,273.9 B/hist`) vs `C1 = 92.19%` (`3,065.5 B/hist`); `Spec 0` beats `C2` by `+1.88%` (`5,956 W / 369 L`), `Spec 5` by `+10.66%`. | Skipping dendritic reception updates on silent ticks forfeits held-evidence stability without saving wire bytes over `C1`. |
| **NR03** | **Zero-Heartbeat Event-Triggered Edge-Loss Cliff (`H12`, observed in `a001` & confirmed in `a002` `C1/C2 hb=0`)** | When wire corruption destroys the sole regime-transition event under `hb=0`, Receiver holds the pre-shift state indefinitely (`~48.8%` accuracy on `H12` in `a001` `Spec 5`). | Event-triggered transmission is **NOT lossless**; periodic heartbeats (`hb=8..32`) are mandatory for corruption recovery. |
| **NR04** | **Lineage & Retraction Mechanisms Yield `0.00%` Aggregate Accuracy Gain** | `Lineage_Disabled` (`0/17,925/0`, `0.00%`) and `Retract_Expire_Disabled` (`0.00%` on `Spec 0`, `-0.01%` on `Spec 5`) despite `883 M` cycle hits, `7.37 M` ambiguities, and `101 K` retractions. | Provenance tracking protects against recycled-evidence inflation (`PF07`), but in our 16 habitats only `H12` injected recycled/retracted roots while carrying valid class labels; habitats with **false-label recycled poison** are needed to test provenance accuracy payoff. |
| **NR05** | **Distributed Transport Latency Tax vs Idealized `Direct_Call`** | `Full_Dendrite_AXON` (`95.39%`) trails `Direct_Call_Equiv` (`99.42%`) by **`-4.03%`** on frozen holdout (`-12.60%` on `H07`). | Honest unavoidable cost of 1–6 tick wire delay, reordering, corruption, queue pressure, and link outages. |
| **NR06** | **`abi_da_to_axt_calls == 0` During Principal Reactor** | `abi_da_to_axt` is exercised in `PF00` round-trip (`6/6` op kinds) and adapter calibration (`100,000` round-trips), while the unidirectional Sensor→AXON→Dendrite dataflow in the reactor only needs `abi_axt_to_da` (`1.819 B` calls). | Documented honestly; bidirectional Dendrite→AXON frame return is a Layer II concern. |
