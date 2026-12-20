# PH-06 · The Reborn Lighthouse — Frozen Campaign Contract

**Directive:** `PHAROS-PH06-REBORN-LIGHTHOUSE-V01`  
**Campaign:** `pharos-ph06-reborn-lighthouse-v01`  
**Predecessor:** `PHAROS_PH05_CONFLUENCE_COMPLETE_SCOPED` (`research:run:pharos-ph05-confluence-v01:ph05-confluence-qual-20261207:a001`)  
**Status:** Frozen prior to PH-06 implementation and verification.

---

## 1. Six Primary Responsibilities (Scope Discipline)

| Territory | Final PH-06 Responsibility |
|---|---|
| **Custody** | Freeze compatible source, binaries, dependencies, and both host + worker environments; enforce zero diff across `rust/`, PH-01..PH-05, BC1-02, BC1-03, and II-02D; reconcile PH-05 gates via crosswalk. |
| **Integrity** | Verify **all live cross-organ pins** (Pharos, GENESIS/Universe, Graph `MaProvider::environment()`, and First Breath `space_id`/`generation_id`/`representation_id`/`currentness`), perform **final read-set revalidation** before returning `RequireCurrent` reports, and verify mid-execution permission transitions (`BeforeEnumeration` -> `BeforeRead` -> `DuringAcquisition` -> `BeforeReturn`). |
| **Worker lifecycle** | Enforce pre-allocation bounded stdin frames (`<= MAX_FRAME_BYTES`) inside `worker-fb`, handle mid-flight cancellation/interruption, detect & recover from stale numerical activations, recover cleanly from worker crash/restart, and enforce bounded shutdown/kill cleanup on `Drop`. |
| **Quality** | Execute focused cross-domain qualification beyond PH-05's constructed compound population across multiple real-world-style permitted domain slices (narrative, regulatory/RFC standards, maritime/hydrographic advisories, clinical/safety notices, software dependency graphs, Unicode/hyphenated tokens) verified against independent naive truth sets. |
| **Resources** | Run one representative integrated assembly (`ph06-assembly`) combining all organs + companion worker, verifying applicable Windows Win32 Job Object `256 MiB` limit assignment/enforcement and bounded resident OS memory within the `900.0 s` outer ceiling. |
| **Release** | Deliver native consumer packaging, documentation (`PH06-NATIVE-CONSUMER-GUIDE-V01.md`), reproducibility receipt (`PH06-REPRODUCIBILITY-RECEIPT-V01.md`), explicit supported/unsupported scope, and final qualification disposition. |

---

## 2. Explicit Non-Goals (Strictly Excluded)

- **No new speed laboratory:** Do not add microbenchmark sweep laboratories or throughput optimization campaigns.
- **No new scheduler research:** Keep the PH-05 selective bounded scheduler unchanged in routing strategy.
- **No protected kernel redesign:** Zero edits to `rust/`, PH-01..PH-05, GENESIS, Graph, First Breath, or BC1 release sources.
- **No reopening PH-05:** Reconcile PH-05's delivered 20-gate matrix vs original Owner GO strictly via the PH-06 crosswalk.
