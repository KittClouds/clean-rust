# HYPOTHESIS-DISPOSITION · FIREFLY X (`SBP-08`)

| ID | Hypothesis | Disposition | Evidence Summary |
| --- | --- | --- | --- |
| `X-C1` | Closed Quotient Composition | **SUPPORTED** | 14/14 finite worlds matched between Moore & BFS with 0 quotient violations and `|Q_min| <= |Reach| <= N_A*N_B*N_Z` (`A1..A8`). |
| `X-C2` | Expanded Interface Requires New Distinctions | **SUPPORTED** | `A3` expands `4 -> 8` classes under conditional flip; `A4` requires channel pending bit `z` (`12` reachable pairs break if omitted). |
| `X-C3` | Redundant Joint Distinctions Under Invariant | **SUPPORTED** | `A2` collapses `4 -> 2` classes under `xA==xB`; breaking invariant exposes `2` forbidden states. |
| `X-C4` | Complementary Information != Architectural Emergence | **SUPPORTED (NULL ARCH)** | `A6` XOR yields `Delta_acc = +0.50`, `Delta_architecture = 0.00` vs simple XOR/unified. |
| `X-C5` | Order & Atomicity Change Safety/Outcomes | **SUPPORTED** | `A5` (`B(A(0))=2 != A(B(0))=1`), `A7` (`prepare_only` race vs `atomic_cas` `0` deliv-stale), `Stage C` (`serial_B_to_A` `0.1977` cov vs `typed` `0.9917`). |
| `X-C6` | Architectural Gain >= 0.05 vs Strong Comparator | **NOT_CLEARED_AS_ARCHITECTURE (MIXED)** | `+0.0236 < +0.05` vs `DEV unified_simple_atomic`, `+0.0000` vs `unified_full_atomic`; clear win only on `DEV`-calibrated bandwidth (`28B` vs `162.4B` replay) and causal inspectability. |
| `X-C7` | Held-Out Compositional Generalization | **SUPPORTED** | `D5`: `+0.3125` (`1.0000` cov vs `0.0000` lookup/simple) and safe `0.0000` wrong abstention on unseen `MIGRATE_ENCRYPTED`. |
| `X-C8` | Bounded Exploratory Spectral Reference | **QUALIFIED_EXPLORATORY** | Exact over `R` & `F2` (`Delta_S(q)` basis match `6/6`), exposes cut-rank/collinear traps (`1.5 vs 6.0`, `0` incr vs `24B` hop), refuses dynamic conflicts (`SPECTRAL_PRICE_NOT_ESTABLISHED`). |
