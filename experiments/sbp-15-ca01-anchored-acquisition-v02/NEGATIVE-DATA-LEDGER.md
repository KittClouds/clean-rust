# NEGATIVE DATA LEDGER (`SBP-15 · CA-1R`)

- **NR-01 (`Immutable Original CA-1 Transport Failure`):** Original `v01` `Gate_CA1_G_Collective_Correction = False` and `audit_sets_ok = 2/120` (`RESULTS.json SHA-256: dccdb0bf...`, `stage_p4_dim3.py SHA-256: 6811bb99...`) remain preserved unmodified.
- **NR-02 (`Deliberate Defective Reference Control`):** Over all `197,568` first-link cases, buggy `R1=L1^-1` failed `169,344` (`85.71%`) and passed only `28224` accidental `P1 x = x` cases (while repaired passed `197,568 / 0`).
- **NR-03 (`Non-Uniqueness of 3 Distinct d=3 Audits`):** Across `393,120` triples (`3,276/chain`), `3,360` (`0.85%`) remain rank 1 (`N=24`) and `174,720` (`44.44%`) remain rank 2 (`N=4`); only `215,040` (`54.71%`) uniquely identify the anchor.
- **NR-04 (`Matched Predecessor Withholding`):** Across `360` forks with real `AcquiredBridge` delivery (`avg 256.25 B`) and withheld new obs, `360/360` remain fully unidentifiable (`168` compat, `0` nz commits).
- **NR-05 (`Historical R7 & Missing-P2 Reconciliation Boundaries`):** Historical `v01` `R7` lacked logged bridge bytes (unreproducible retrospectively beyond `R3.1` fresh check); `P3.8` missing-`P2` requires also blocking `Mhat2*Mhat1` reconstruction.
