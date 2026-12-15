# Capability Report (`sbp-03-authority-of-change-v01`)

**Disposition:** `INDEPENDENT_EXPLORATORY_RESEARCH` (`Qualification: HOLD`)

1. **Field-Conditioned Authority (`Stage A`):**
   - Separating identity interval, relation interval, verified timestamps, duplicate rejection, conflict defer, and retraction-aware anchors (`V06_explicit_version_and_authority`) reached **`1.0000` accuracy / `0.0000` harm** across 12 validity regimes (`noisy_id`, `N = 1,440` trials / `120` paired clusters) vs `V02_packet_freshness` (`0.5833` acc / `0.4167` harm).
2. **Dependency & Relevance Calibration (`Stage B`):**
   - `E09_calibrated_chain` (provenance dedup + pairwise correlation discount + retraction checks) achieved **`1.0000` accuracy / `0.0000` harm / `1.0000` valid-opportunity coverage** even under stripped/forged provenance (`C_noisy_forged_prov`), outperforming `E05_event_dedup` (`0.5000` harm) and `E07_public_dep_graph` (`0.4167` harm in `B/C`).
3. **Epistemic + Geometric Arbitration (`Stage C`):**
   - Both unified bilinear calibrated arbitration (`C5`) and separated `IVF` (`C8`) achieved **`0.0000` harm** at **`+0.2167` (`p*=0.50`) / `+0.1833` (`p*=0.75`)** expected utility, while `C9` bounded probing pushed `p*=0.50` utility to **`+0.4007`** (`0.4167` coverage). Pre-commit atomic version/retraction/feasibility checks (`atomic_commit_if_valid`) caught **`1.0000`** of TOCTOU invalidations.
4. **Bounded Supersession Integrity (`Stage D`):**
   - `S5_wb_tombstone_unknown` (`628 B`, `+252 B` over `S1`) reached **`0.0000` stale return** across eviction, delayed packets, unreplaced retraction, historical query (`1.0`), and same-value `v4` reissue (`1.0`).
