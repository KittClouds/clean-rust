# TOMOGRAPHIA-A001 · Negative Results & Observational Limits

**Campaign:** `physis-mycelium-v01` · **Attempt:** `tomographia-a001` · **Authority:** `proposed` / `HOLD` / `ai_only_self_audit`

---

## 1. Classical Measurement-Disturbance Collapse on Living Matter (`T2` & `T3`)

- **`T2` Quadrant Collapse:** Sequential boundary probing on a living gel (`A0 = 512`, `mean_disturb_L1 = 6,905`, `max = 10,839`) collapsed `L2` quadrant localization from **`46/50` (`92.0%`, frozen)** to **`12/50` (`24.0%`, chance)**.
- **`T3` Band Erasure:** Even for the optimal `ADAPTIVE` observer, living Probes 1–2 (orientation) read cleanly (`96/96`), but overwrote the finer spatial band memory (`disturb = 6,076`), dropping `band` accuracy from **`96/96` (`100%`) → `48/96` (`50.0%`, chance)**.
- **Open Research Boundary:** Low-amplitude sub-threshold probing (`A0 < theta_flux` where `|du| < theta` on cold seams so the probe cannot carve new seams) is an immediate next target for non-destructive living tomography (`tomographia-a002`).

## 2. Boundary Opacity Under Sub-Reach Probes (First-Run Failure)

- In our initial run with `A0 = 192` and opposite-wall-only readout at distance `7`, every boundary probe decayed to `0` (`boundary_L1 = 0` on all 3 `T1` pairs, `T2`/`T3` at chance). A boundary observer's interrogation amplitude must exceed the tissue's diffusive decay length — creating a fundamental **visibility-vs-disturbance tradeoff** on living matter!

## 3. `T2` `L3` Experience-Class Ceiling (`30/60 = 50%`)

- Even on frozen tissues where `L0 = 56/60` (`93.3%`) and `L2_quad = 46/50` (`92.0%`), simple boundary threshold rules recovered `L2_orient = 34/60` (`56.7%`) and `L3` 6-way experience class at only **`30/60` (`50.0%`)**, empirically proving that **success at `L0`/`L1`/`L2_quad` does not imply `L3` history recovery**.

## 4. Flux-Driven `TERO_FLUX` Cold-Start Failure (`T4`)

- Under `TERO_FLUX`, cold `k_min = 4` chokes initial flux $Q = (K \cdot |\Delta u|) \gg 9$, stalling 1D carving (`g1_cold = 1` vs `PHYSIS` `4`) and preventing isolated point-source breakout (`G4 = 64p → 64p`). Furthermore, `TERO_FLUX` **did not eliminate** the `STRIPE_H` transverse-leakage inversion (`dK = -513` vs `PHYSIS` `-486`).
