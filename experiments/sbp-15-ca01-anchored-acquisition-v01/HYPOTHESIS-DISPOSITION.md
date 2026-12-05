# HYPOTHESIS DISPOSITION (`SBP-15 · FIREFLY XVII CA-1`)

- **CA1-H1 (Exact Instrument Agreement Ref A == Ref B == Ref C):** `SUPPORTED` (`0` disagreements across `GL(2,2)` `6`, `GL(3,2)` `168`, partial ranks, and `60` DEV checks).
- **CA1-H2 (Reciprocal `A -> B -> A -> B` Acquisition & Independent Donor-Off Execution):** `SUPPORTED` (`1,296/1,296` `d=2` exact, `120/120` `d=3` core exact, `120/120` `K=8` depth exact; `0` donor calls/refits).
- **CA1-H3 (Centralized Ordinary Exact Solver Matches Reciprocal Capabilities):** `SUPPORTED` (`R4_centralized` `1,296/1,296`, `d=3` `120/120` — confirms non-superiority of reciprocal vs pooled exact solve).
- **CA1-H4 (Wrong Anchors Preserve Composite Consistency While Breaking Every Constituent):** `SUPPORTED` (`6,480/6,480` wrong standalone + exact composite on `d=2`; `120/120` on `d=3`).
- **CA1-H5 (Transported Audit Rank Uniquely Determines Compatible Anchor Sets):** `SPLIT_VERIFIED_D2_BLOCKED_D3_DEFECT` (`d=2` `0` set disagreements across `15,552` singles and `85,536` pairs; `d=3` `audit_sets_ok=2/120` due to preserved `stage_p4_dim3.py` `Ls[-1]` bug).
- **CA1-H6 (Authorized Selective Repair Restores Closure While Preserving `M_ind = I` and Respecting Integrity Controls):** `SUPPORTED` (`216/216` `C3_dep_repair` exact, `M_ind` exact, `0` integrity violations).
