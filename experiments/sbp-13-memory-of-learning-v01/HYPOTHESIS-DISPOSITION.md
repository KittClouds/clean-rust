# HYPOTHESIS DISPOSITION (`XV-P1 .. XV-P8`)

| Hypothesis | Title | Disposition | Key Evidence |
|---|---|---|---|
| **XV-P1** | Functional divergence | **SUPPORTED (Exact + Empirical)** | Identical current maps diverge in gradient flow (A1 S1/S2 `0.0` vs `0.9340`), continuation quotients (A2 `(1,0)` vs `(2,0)`), and Age 0 vs 500 plasticity (B2 ReLU). |
| **XV-P2** | Sequential adaptive potential | **SUPPORTED (Exact)** | Stage A0 proves online reserve `5/6` (`0.8333` oblivious) < offline foresight `6/6` (`1.0000`), and 1-relocation restores `6/6`. |
| **XV-P3** | Learning-memory continuity | **SUPPORTED** | Preserving `w` alone (`ctx_map_nlms_bank`, `E2` MSE `0.1496`, `E5` coverage `0.00`) fails continual/retraction obligations that packed `(G,b,c)` and selective receipts preserve. |
| **XV-P4** | Latent plasticity degradation | **INCONCLUSIVE (DEFECT / NEGATIVE C1)** | Stage B2 ReLU hit `nan` (`NaN`) at Age 0 (`4.17e8` at Age 10, `0.50990` at Age 500, `dead=0.1%`, `Gate C1=False`) under DEV/EVAL input mismatch; `tanh` showed zero degradation (`0.2480 -> 0.2418`). Exact latent decay holds independently in Stage A4/C2. |
| **XV-P5** | Selective restoration | **INCONCLUSIVE / MIXED (NEGATIVE C2)** | Stage B3 ReLU causal selective renewal reduces Age 500 MSE only trivially (`0.50990 -> 0.50631`, `old_drift=0.00036`, `Gate C2=False`); exact causal geometry restoration is demonstrated cleanly in linear Stage C4 (`0.2537 -> 0.0816`). |
| **XV-P6** | Evidential resilience | **SUPPORTED (SCOPED)** | Stage D1 (`dmin_greedy` preserves `d_min`): at k=8 `adv1=1.0000` vs `0.9560`, at `k=10..12, p in {0.1,0.25}` `dmin_greedy` exceeds `rank_greedy`/`fifo`, whereas at `k=6, p=0.25` heldout acc is `0.5694` vs `0.5824`. |
| **XV-P7** | Lawful continuity | **SUPPORTED** | Gate D exact discrepancy fp64=1.01e-14 / fp32=1.67e-06; D3 exposes naive adaptive subtraction divergence (`0.00240`). |
| **XV-P8** | Integrated continuity (Qualification: HOLD) | **SUPPORTED ON FUNCTIONAL CONTINUITY** | Gate E=True (`1.0000`), Gate G=True, Gate F=False (`diff=+0.0000` vs `ctx_packed_ridge_fp32`), E3=`1.0000` vs `0.0000`, E5=`0.9833` vs `0.0000`. |
