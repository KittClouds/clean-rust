# Stage P Results · Mandatory Audit Admission & Authority Sequence Repair (`sbp-15-ca02-audit-admission-v01`)

- **Campaign:** `sbp-15-ca02-audit-admission-v01` (`Qualification: HOLD`, `Review: ai_only`)
- **Parent Attempt (Preserved Immutable):** `research:run:sbp-15-ca02-acquired-geometry-v02:firefly17-ca02r-20261203t1504z:a001`
- **Gate P Verdict:** `FAIL` (CA-3 EVAL prerequisite cleared: `False`)
- **Fresh Seed Populations:** `DEV=[12111, 12222, 12333]`, `EVAL={'F1': 117101, 'F2': 118202, 'F3': 119303, 'F4': 120404, 'F5': 121505}` (`120` paired chains/world x `6` worlds = `720`/policy); inherited tuning `ridge=0.0`, `tsvd=1e-12`, `F4=10.0` (unchanged, not re-tuned).

## Key Repaired Findings (Actual Request -> Validate -> Admit -> Hash-Bound Commit)
- **Deterministic 6-Audit Regression (`A0->B1->A2->B3`):** `6` attempted / `6` admitted / `0` rejected / `6` used; Worker `B` now receives monotonic `ev_aud` sequence across `M1` and `M3` (`OBSOLETE_AUTHORITY_SEQ` collision fixed while stale/duplicate rejection remains intact across `12/12` negative tests).
- **Repaired `k=30, sigma=0.001` (`F2_fixed2_weak` vs CA-2R defect):** `F2_fixed2_weak` now admits `720/720` audits (`0` rejected): NovelComp `100.0%`, Joint4 `100.0%`, loss `0.00001`, matching `F6_matched_f2_seq` identically (`NovelComp 100.0%`, loss `0.00001`).
- **Repaired `k=30, sigma=0.001` (`F5_governed_cert` vs `F6_matched_f5_seq`):** `F5` admits `399/399` audits: NovelComp `33.3%`, loss `0.66667`, matching chronological `F6_matched_f5_seq` identically (`NovelComp 66.7%`, loss `0.33335`).
- **Repaired `k=100, sigma=0.001` (`F2`):** `720/720` audits admitted, NovelComp `100.0%`, Joint4 `100.0%`, loss `0.00002`.
- **Paid IPC Direct-Only Reference:** `INT_k30_s0.001` NovelComp `100.0%`, loss `0.000004`, `11688` req+resp bytes; `INT_k100_s0.001` NovelComp `100.0%`, loss `0.000004`.
- **Measurement & Runtime:** `80.20s` EVAL wall, process-tree peak `78.688 MiB`, priority `0x4000`, freeze drift `0`, `unreleased_allocs=0`.

## Deliverable Index
- `AUDIT-ADMISSION-REGRESSION-RECEIPT.json`
- `CANDIDATE-CERTIFICATE-BINDING-VERIFIER.json`
- `REPAIRED-R4-STATEFUL-INTEGRATION-ATLAS.md` & `REPAIRED-R4-RESULTS.json`
- `REPAIRED-F6-MATCHED-REPLAY-REPORT.md`
- `AUDIT-AUTHORITY-REPAIR-DIFF.patch`
- `STAGE-P-GATE-DISPOSITION.json` & `STAGE-P-GATE-DISPOSITION.md`
- `ENVIRONMENT-AND-MONITOR-RECEIPTS.json`
