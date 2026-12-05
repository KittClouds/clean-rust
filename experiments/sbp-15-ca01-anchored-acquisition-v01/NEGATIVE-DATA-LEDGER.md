# NEGATIVE DATA LEDGER (`SBP-15 · FIREFLY XVII CA-1`)

- **ND-01 (`No Bridge / One-Way / Withheld New Evidence`):** `R0_isolated` identifies only `1.00/4`, `R1_oneway` only `2.00/4`, and `R7_withheld_new` leaves `[0, 0, 0]` stages identifiable even with exact bridge supplied.
- **ND-02 (`R5 Product-Only Execution`):** Correctly executes composite `Pi` (`5184/5,184`) yet fails standalone `Mi` whenever `M_prev != I` (`stage rates [1.0, 0.166667, 0.166667, 0.166667]`).
- **ND-03 (`R8 Matched Sham Bridge`):** Achieves exact `216/1,296` (`0.1574 = 1/6`) solely by uniform chance (`M0_sham == M0`).
- **ND-04 (`Unanchored Forced Completion Boundary`):** Uniform prior over `216` classes yields `1/6` full-map and `1/3` nonzero-query forced accuracy (`0` justified ambiguous commits).
- **ND-05 (`Contradiction Source-Blame Ambiguity`):** Conflicting `(x, y_true)` vs `(x, y_bad)` empties `H(D)` (`216/216`) without identifying which source lied.
- **ND-06 (`Redundant Cross-Stage Audits`):** `23328/85,536` cross-stage pairs collapse onto the same transported vector (`N=2`, zero rank gain).
- **ND-07 (`Missing P2 Archive Blockage`):** Without `P2` or downstream audit, `M2` and `M3` remain unidentifiable (`216/216` deferred) after anchor repair.
- **ND-08 (`Stage P4 Transport Recurrence Implementation Defect`):** In `src/stage_p4_dim3.py` lines 108-110, `Rs.append(ref_b_inv(Ls[-1]))` executed after `Ls.append(Li)`, setting `R_i=inv(L_i)` instead of `inv(L_{i-1})`. Resulted in `audit_sets_ok = 2/120` and `Gate_CA1_G_Collective_Correction = False` (Section 7 defect preserved without unapproved rerun; see `DEFECT-AND-REPAIR-PROPOSAL.md`).
