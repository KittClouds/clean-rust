# UNRESOLVED HISTORICAL SEAMS (`Stage R0.3 · Read-Only Audit`)

## 1. E5 Candidate `98.33%` (`118/120`) vs `stats_plus_receipts` `0.00%` (`0/120`)
- **Classification:** **Reconciled (Table Metric Omission Defect)**.
- **Evidence (`stage_e_continuity_vault.py` lines 225, 565–579):** `E5_retract_4of32` creates `A (revocable=True)` and `B (revocable=False)`. `stats_plus_receipts` forces `keep_receipts=True` for *all* contexts, so `B` hits `AllocationCapError` (`3,300 + 708 + 2,432 = 6,440 B > 4,096 B`) on `deliver_support_and_feedback`, deferring `B` (`cB = 0.0`). Because `pass` requires `cB == 1.0`, `stats_plus_receipts` scores `0.0000` (`0/120`), while `CONTINUITY-CAPSULE-ATLAS.md` displayed only `ret['coverage']` (A's retraction coverage `1.0000`) and persisted bytes `4008.0`. Meanwhile `continuity_capsule` (`0.9833`) & `joint_full_history_diag` (`118/120`) failed `mseA <= 0.10` in `2/120` F2/F4 episodes after removing 4 of 32 points.

## 2. B1 Replay Mechanisms Reporting `128 B` Peak Footprints
- **Classification:** **Confirmed Defect (Modeled vs Physical Allocation Omission)**.
- **Evidence (`stage_b_survival_and_age.py` lines 135–140, 239):** `_charge_state()` was invoked at line 239 *before* `_learn_step` appended items to `rep_buf` (`len(rep_buf) == 0 -> d*4 + 64 = 128 B`), and `_learn_step` never re-invoked `_charge_state()` for `replay_*` or `joint_history_oracle_diag`. Reported `peak_bytes=128` omitted replay buffer memory entirely.

## 3. D2 FIFO Retraction Coverage `1.00` vs Negative Prose
- **Classification:** **Reconciled (Phase Ordering Distinction)**.
- **Evidence (`stage_d_evidence_authority.py` lines 250–345):** Before `gen2` (`8` events) arrives, `overlap8_merge` contains `24` unique IDs matching `cap=24`, so pre-gen2 `retract_1=1.0` and `retract_4=1.0` retain all IDs. After `gen2` pushes total unique records to `32 > 24`, oldest IDs `0..7` evict and `reissue_gen2` drops to `0.0`.

## 4. D3 Nonzero Discrepancy vs `ce15_divergence_demonstrated = False`
- **Classification:** **Confirmed Defect (Threshold / Prose Mismatch)**.
- **Evidence (`stage_d_evidence_authority.py` line 403):** Observed Huber IRLS vs fixed-weight subtraction discrepancy is `mean=0.002403`, `max=0.013001`, yet code required `mean > 0.01` (`ce15_divergence_demonstrated=False`), contradicting `COUNTEREXAMPLE-LEDGER.md` item `#15` (`demonstrated`).

## 5. Manifest Count `53` vs `51` Visible Deliverable Map Entries
- **Classification:** **Reconciled**.
- **Evidence (`build_sbp13_deliverables.py` lines 296–308):** `REQUIRED_52_DELIVERABLES` excludes `REPRODUCTION-RECEIPTS.json` (`51` files), adds `CONTINUITY-VAULT-RAW-TRAJECTORIES.jsonl.gz` (`len(deliverables)=52`), and computes `deliverable_count_hashed = len(deliverables) + 1 = 53` (source `.py` scripts are hashed separately in `frozen_source_sha256`).
