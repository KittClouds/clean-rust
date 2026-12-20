# Historical Exposure & `a001` (`399 / 159 / 240`) Reconciliation

Preserves `sbp-15-ca02-audit-admission-v01` Attempt `a001` untouched and reconciles its inherited exposure and `F5` audit counts.

## 1. Preserved `a001` Exposure Ledger Ownership
- Original [a001/EXPOSURE-LEDGER.jsonl](file:///c:/code%20land/clean-rust/experiments/sbp-15-ca02-audit-admission-v01/EXPOSURE-LEDGER.jsonl) contains `10` entries (`4` `DEV` regression + `6` `EVAL` cells `117101..121505`) stamped with inherited `ca02r_common.py` labels (`sbp-15-ca02-acquired-geometry-v02` / `a002`).
- **Actual Provenance:** All `10` entries belong strictly to Stage P Attempt `a001` (`sbp-15-ca02-audit-admission-v01`, run `research:run:sbp-15-ca02-audit-admission-v01:firefly17-stagep-20261203t2120z:a001`); CA-2R `a002` used separate seeds `107101..111505`.

## 2. Independent Reconciliation of `INT_k30_s0.001` `F5_governed_cert` (`399` vs `159`)
- From immutable `a001/REPAIRED-R4-RESULTS.json`: `total_attempted = 399`, `total_admitted = 399`, `total_rejected = 0`, `total_used` (= committed-stage audits only) `= 159`, `mean_defers = 2.0`, `mean_blocked_opps = 1.0`.
- Exact accounting difference: `399 admitted - 159 committed = 240`.
- Because `mean_defers = 2.0` and `mean_blocked_opps = 1.0` across `120` paired episodes, `M1` succeeded on every chain (consuming `159` audits across `M1`), and `M2` (`i=2`) requested & admitted `2` audits per chain (`120 x 2 = 240`) before deferring on `eps > 0.10` (`M3` was blocked without receiving audits). Thus `159 committed + 240 deferred at M2 = 399 admitted`, `0` un-entered.
- **Traceability Limitation in `a001`:** `a001` retained sample `F1` trajectories rather than all `4,320` per-chain identity records; `a002` resolves this permanently via `ACTUAL-EVIDENCE-IDENTITY-LEDGER.jsonl` across all `4,320` chains.
