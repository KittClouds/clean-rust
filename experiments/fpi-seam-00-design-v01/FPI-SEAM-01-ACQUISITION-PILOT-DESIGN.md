# Prospective `FPI-SEAM-01` Acquisition Pilot & Staged Gate Design (`DESIGN_ONLY`)

> [!IMPORTANT]
> **Status:** `ARCHITECTURE_DESIGN_ONLY` · `execution_authorized: false` · `Qualification: HOLD` · `New neural fits: 0`. No training, neural fit, or confirmation access is authorized under `FPI-SEAM-00`.

## 1. Five Staged Advancement Gates (Each Requiring Separate Owner GO)

1. **`SEAM-01` — Acquisition Feasibility:** Can separated `SEAM-A`, `SEAM-B`, and `SEAM-C` acquire unfamiliar `GF(3)` affine rules natively at matched parameter count (`<= +-5%` vs `PlasticCTMFastPW64` `~193,088 B`) without relying on monolithic `16 x 16` matrix entanglement?
2. **`SEAM-02` — Continuation Sufficiency & Preservation (`Same-Host`):** Does separating `(e, d)` with independent budgets (`||e|| <= C_e`, `||d|| <= C_d`, zero global clipping) beat `SingleMatrix_PlasticCTM` (`C01`), `SEAM_NoDev` (`C05`), and `SEAM_ShuffledRandom_d` (`C06`) on Resolving gain and Redundant `H0` preservation (`det_dH0 <= 0.05` nat)?
3. **`SEAM-03` — Shared Canonical `U` Portability (`Host Swap`):** Can `(e, d)` + `U_shared` move cleanly across distinct neural host wrappers (`(B_1, t_1) <-> (B_2, t_2)`) satisfying `W2` commutativity (`max_diff <= 1e-6`)?
4. **`SEAM-04` — Independent Learner Compatibility (`Cross-Seed`):** Can independently trained recipients (`U_R != U_D`, separate seeds) achieve positive `H1` adaptive continuation on `(e_D, d_D)` above own Frozen, Empty, Withheld, and Sham controls (distinct from `C09` Donor-Runtime Capsule)?
5. **`SEAM-05` — Multi-Function Coexistence & Protected `H2`:** Deferred completely until `SEAM-01..04` establish reliable single-function separation and continuation.

## 2. Prospective `SEAM-01` Experimental Protocol (Pre-Registration Draft)

- **Populations (Strictly Opened `TRAIN` & Fresh `DEV/TUNE`; `54 DEV_CONFIRM` Sealed):**
  - Training distribution: existing disjoint `DEV_TRAIN` rules (`135` affine rules, excluding `TUNE`/`CONFIRM`) across both canonical (`K`) and coordinate-assisted (`G1`) public frames.
  - Opened developmental test beds (`0` neural weight updates): (i) `Pop_K_Canon_216` & `Pop_G_Coord_85` (for legacy continuity comparison), (ii) fresh rank-`0..4` acquisition steps (`8` support + `16` disjoint queries), and (iii) rank-4 coupled-posterior `Witness A/B` diagnostic probes (`I-S` rule `14` & `83` counterparts) to distinguish `SEAM-C` from factorized `SEAM-A/B`.
- **Candidate Sweep & Controls:** Train matched `<= 193 KB` variants (`SEAM-A`, `SEAM-B`, `SEAM-C` with `d_dim in {0, 4, 16}` and `>= 2` independent seeds) ONLY after an initial preflight wall/CPU timing check fits within a contracted CPU budget (separate Owner GO required).
- **Mandatory Go/No-Go Thresholds for `SEAM-01`:**
  1. `W1..W4` mathematical ABI & `H0` invariants pass (`max_prob_diff <= 1e-6`);
  2. Native acquisition matches or beats `PlasticCTM` (`K_M11 u300`) accuracy/CLL on opened rank-4 canonical and coordinate-assisted `DEV` splits;
  3. Non-trivial structured `d` causal contribution (`C04` beats `C05` and `C06` on continuation proper loss).
- **Custody & Ledger Fix:** Emit `RESOURCE-LEDGER.json` alongside `.jsonl` so live Kammi Library indexer assigns a `linked_artifact_id` to every run ledger automatically.
