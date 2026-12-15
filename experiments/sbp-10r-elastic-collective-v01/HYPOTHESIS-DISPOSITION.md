# HYPOTHESIS DISPOSITION (`XII-ER1` – `XII-ER6`)

| ID | Hypothesis | Disposition | Supporting Quantitative Evidence |
|---|---|---|---|
| `XII-ER1` | Finite headroom ceilings cap achievable gain | **CONFIRMED** | Stage 0B (`77.42%` of XII `F2` fixed loss = unseen revocations) & Stage A (`0%` stationary/static-hybrid headroom vs `45%-61%` localized crossover). |
| `XII-ER2` | Dependency closure & overhead govern local advantage | **CONFIRMED** | Stage A2/B/E: `selective_regional` saves `87.5%` copied bytes at `1/8` closure (`60 B` vs `480 B`) & Stage E `Gate F=False` (`-30.1%` vs streaming global), while `E4` global coupling removes local savings. |
| `XII-ER3` | Local viable migration preserves unaffected service & obeys tight caps | **CONFIRMED** | Stage B (`unaffected_continuity = 1.0000`, `916 B <= 1024 B` vs `dup` blocked at `1056 B`) & Stage E5 (`Gate G=True`, `cov=0.7950`, `0` cap violations). |
| `XII-ER4` | Genuine budgeted density/hotset/fault shifts yield net adaptive gain over optimized static hybrids | **CONDITIONALLY CONFIRMED (LOCALIZED CROSSOVERS)** | Stage C (`K8_loc_crossover` gain over static hybrid) & Stage E2 (`EFO` outperforms `optimized_static_hybrid`), while stationary, uniform, unobservable, and shared-coupled regimes yield null/negative gain. |
| `XII-ER5` | Zero adaptive gain under stationary/static-equivalent/unobservable/too-fast regimes | **CONFIRMED** | Verified directly in `insuff_*`, `C2 fixed_count_uniform`, `D2 public_indistinguishable`, `E1`, `E3`. |
| `XII-ER6` | Integrated `EFO` clears Gates `D` & `E` simultaneously against strongest fixed & simple local adaptive | **CONFIRMED ON LOCALIZED CROSSOVER** | Gate D `True` (`+58.55%`, Fam CI `[0.03137, 0.03361]`), Gate E `True` (`+55.68%`, Fam CI `[0.0279, 0.02987]`), Stationarity Gate C `True`. |
