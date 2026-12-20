# REORGANIZATION-AND-VIABILITY-ATLAS · FIREFLY XII (`SBP-10 Stage A`)

Dual exact verification (`Moore refinement` + `Pairwise BFS`) confirmed `0` violations across `A1` (`32` states / `256` edges), `A4 safe_tx` (`22` states / `154` edges), and `A4 bad_rollback`, plus exact fixed-point viability elimination (`A5`) and belief-support twin analysis (`A6`).

- **Lossless Migration (`A1`):** Verified (`True`) across sparse, packed, common+private, and duplicated layouts.
- **Irreversible Merge (`A2`):** Verified (`True`) that expanding capacity after lossy sum compression fails to recover bit 0 (`0.50` error).
- **Authority Containment (`A3`):** `16/16` conservative sound vs `4/16` optimistic expansion.
- **Transactional Safety (`A4`):** `0` stale commits & `0` rollback resurrections when retaining intervening revokes.
- **Viability Fixed Point (`A5`):** `V_inf = [0, 1]` excludes doomed intermediate states.
- **Progress vs Suppression (`A6`):** `total_suppression` yields `0.00` progress; `public_probe_then_act` hits `1.00` safe progress.
