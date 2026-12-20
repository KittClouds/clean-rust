# GF-05 Hypothesis Crosswalk v01

Run: gf05-native-fresh-v01-a005. All statuses are scoped to the synthetic V03 fixtures and are not universal claims.

| ID | Result | Evidence and limit |
|---|---|---|
| H-V-01 Affected-region repair preserves exact structural and distance outputs. | Partially supported. | 288 graph mutations; 7,962,624 reachability and the same number of distance pair decisions; zero Rust/Python parity mismatches. Insert/decrease use exact updates. Reachability deletion/increase reconstructs; weighted deletion/increase repairs selected rows. Fixed universe, maximum 256 vertices. |
| H-V-02 Dependency topology predicts repair amplification better than edit count alone. | Partially supported; not admitted as selector. | DEV-fit ancestor-row predictor improves MAE over constant edit-count predictor on SELECT (16.95 vs 33.65) and STRESS (36.57 vs 62.09), but errors remain high. Feature acquisition and held-out selector regret are material. |
| H-V-03 Anchor-bound ranking reserves reduce numerical reacquisition under bounded changes. | Supported within tested bounded changes. | 144 ranking updates, 1,151,232 query comparisons, zero ordering mismatches. Frontier: 2,253,824 coordinate products vs 73,678,848 full; no frontier fallback or refill occurred and cap exhaustion was not exercised. |
| H-V-04 Persistent storage sharing benefits sufficiently localized mutations. | Partially supported. | 18 V03 cells, zero payload mismatches. Small pages reduce modeled retained payload and often reduce single-run time on SELECT/STRESS; large pages can lose on both retention and time. Physical I/O, cache-cold and peak private memory unavailable. |
| H-V-05 Value equivalence alone is insufficient for witness and transition preservation. | Supported in synthetic controls. | Equal distance 2 retained across deletion while the old path became invalid; a new witness was recovered. Six dependency/evidence/permission cases preserve distinct computational and authority identity. |
| H-V-06 Revision publication preserves consistent generations across interruption and concurrent access. | Partially supported. | Three committed generations, one stale-head refusal, pinned-reader and verified restore controls. Process-exit tests only; no OS crash, power-loss, hardware-cache or branch-root publication. |
| H-V-07 Selective maintenance outperforms reconstruction in identifiable bounded regimes. | Partially supported; no general winner. | One-run graph aggregate candidate maintenance was 80.68 ms plus 5.26 ms witness validation vs 141.25 ms reference reconstruction. Storage wins depend on role/page size. DEV-fit selector incurred 13.46 ms SELECT and 64.50 ms STRESS regret. Complete admission costs and latency distributions are absent. |

Canonical receipts: ../results/gf05-native-fresh-v01-a005/GF05-EXECUTION-RECEIPT-V01.json, GF05-TOPOLOGY-SELECTOR-ANALYSIS-V01.json, and GF05-INDEPENDENT-PARITY-RECEIPTS-V01.json.
