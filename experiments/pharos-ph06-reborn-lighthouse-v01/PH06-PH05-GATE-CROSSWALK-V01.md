# PH-05 Original Owner GO ↔ Delivered Gate Matrix Crosswalk

**Campaign:** `pharos-ph06-reborn-lighthouse-v01` (Reconciliation artifact per PH-06 Charter; PH-05 remains frozen and unmodified)  
**Reconciles:** Original Owner GO Sec. 54 (`PH05-G00..PH05-G19`) vs [`PH05-GATE-MATRIX-V01.json`](file:///C:/code%20land/clean-rust/experiments/pharos-ph05-confluence-v01/PH05-GATE-MATRIX-V01.json)

---

## 1. Gate-by-Gate Reconciliation Table

Notice that [`PH05-GATE-MATRIX-V01.json`](file:///C:/code%20land/clean-rust/experiments/pharos-ph05-confluence-v01/PH05-GATE-MATRIX-V01.json) retained 20 `PH05-G00..PH05-G19` identifiers, but reassigned several gate slots (e.g., splitting freeze/isolation/environment/geometry across `G00–G04`, packing all 6 circuits + 20 controls + oracle into single gates `G06/G07/G12`, and splitting cache/memory/runtime/fmt/test/DV across `G13–G18`). Every original Owner GO responsibility is accounted for below, alongside three explicit integrity seams carried forward into PH-06:

| Original Owner GO ID & Responsibility | Delivered `PH05-GATE-MATRIX-V01.json` Mapping | Original-Scope Status | PH-06 Disposition / Seam Note |
|---|---|---|---|
| **PH05-G00** · Predecessor and dependency custody | `PH05-G00` (Pre-Freeze Contract & Lock Hashes) + `PH05-G01` (Protected Non-Mutation) | `PASS` | Preserved in PH-06 Custody (`PH06-CUSTODY-MANIFEST-V01.json`). |
| **PH05-G01** · Native isolated BC1 integration | `PH05-G02` (Isolation Safety & No-Unsafe Build) | `PASS` | Re-verified in PH-06 Custody & Worker Isolation. |
| **PH05-G02** · Shared evidence environment | `PH05-G03` (Shared Epistemic Language & Pin Revalidation) | `PASS_SCOPED` | **PH-06 Seam:** PH-05 recorded GENESIS, Graph, and First Breath pins without live revalidation of non-Pharos pins before return; resolved in PH-06 **Integrity**. |
| **PH05-G03** · Typed acquisition obligations | `PH05-G03` (Shared Language) + `PH05-G06` (Circuits 0–VI) | `PASS` | Fully verified (`types.rs`, `scheduler.rs`). |
| **PH05-G04** · Source-coordinate and provenance integrity | `PH05-G04` (Permission Gate & Coordinate Geometry) + `PH05-G12` (Oracle) | `PASS` | Preserved cleanly (`relate_coordinates`, `resolve_verified_interval_authorized`). |
| **PH05-G05** · GENESIS-to-Pharos cooperation | `PH05-G06` (Circuits 0–VI) + `PH05-G07` (Controls 03, 05, 09) | `PASS` | Preserved; DENY filtering before hint push repaired in PH-05. |
| **PH05-G06** · Identity-guided lexical and reverse acquisition | `PH05-G06` + `PH05-G08` (Batched Reverse) | `PASS` | `7.08x` speedup (`441` reads saved) on 8-ID batch. |
| **PH05-G07** · Registered graph cooperation | `PH05-G06` + `PH05-G07` (Controls 04, 07, 08, 17) | `PASS_SCOPED` | **PH-06 Seam:** Graph topology & authority digests checked against `MaProvider::environment()` explicitly in PH-06 **Integrity**. |
| **PH05-G08** · Numerical-to-identity cooperation | `PH05-G06` + `PH05-G07` (Control 06) | `PASS_SCOPED` | **PH-06 Seam:** First Breath `generation_id`/`representation_id`/`currentness` pin verification completed in PH-06 **Integrity**. |
| **PH05-G09** · Selective numerical recruitment | `PH05-G06` + `PH05-G10` | `PASS` | Small-row `validate_depth` clamp & space refusal verified. |
| **PH05-G10** · Compound evidence composition | `PH05-G06` + `PH05-G09` | `PASS` | `compose_witnesses` groups by `(resource_id, revision_id)` with exact `CoordinateRelation`s. |
| **PH05-G11** · Sound restriction and heuristic distinction | `PH05-G07` (Controls 10, 11) | `PASS` | `HeuristicRecruitment` vs `SoundWithinDeclaredObligation` preserved. |
| **PH05-G12** · Permission and authority conservation | `PH05-G04` + `PH05-G07` (Controls 07, 08, 09, 15) | `PASS_SCOPED` | **PH-06 Seam:** Mid-execution permission transitions (`BeforeReturn` after cross-organ hops) & final read-set check verified in PH-06 **Integrity**. |
| **PH05-G13** · Cross-organ currentness and recovery | `PH05-G07` (Controls 13, 14, 16, 20) + `PH05-G13` (Cache Invalidation) | `PASS_SCOPED` | **PH-06 Seam:** Non-Pharos live pins, stale worker reactivation, and worker crash/restart lifecycle verified in PH-06 **Integrity** & **Worker lifecycle**. |
| **PH05-G14** · Completion and bounded recruitment | `PH05-G07` (Controls 18, 19) | `PASS` | **PH-06 Seam:** Pre-read bounded stdin framing (`MAX_FRAME_BYTES`) & worker interruption cleanup added in PH-06 **Worker lifecycle**. |
| **PH05-G15** · Independent evidence verification | `PH05-G12` (Differential Oracle) | `PASS` | `0` disagreements across brute-force surface/BFS/geometry oracle. |
| **PH05-G16** · Comparative cooperative evaluation | `PH05-G09` (Arm A vs D) + `PH05-G10` (Arm E & Sham Ablation) + `PH05-G11` (Cross-Domain Excerpts) | `PASS_SCOPED` | Honest tie between `Arm D` and `Arm E` preserved; cross-domain transfer expanded in PH-06 **Quality**. |
| **PH05-G17** · Computational and resource economics | `PH05-G05` + `PH05-G08` + `PH05-G14` + `PH05-G15` | `PASS_SCOPED` | `19.8 MiB` combined peak WS (`3.608 s / 900.0 s`) measured outside Win32 Job enforcement; Win32 Job enforcement qualified in PH-06 **Resources**. |
| **PH05-G18** · Native consumer readiness | `PH05-G06` (Demo) + `PH05-G16` (Fmt/Clippy) + `PH05-G18` (DV Omission) | `PASS_SCOPED` | Final packaging, scope statement, & reproducibility finalized in PH-06 **Release**. |
| **PH05-G19** · Reproduction and evidence integrity | `PH05-G00` + `PH05-G17` (147 tests) + `PH05-G19` (Library & Notebook Readback) | `PASS` | Deterministic reproducibility re-verified in PH-06 **Release**. |
