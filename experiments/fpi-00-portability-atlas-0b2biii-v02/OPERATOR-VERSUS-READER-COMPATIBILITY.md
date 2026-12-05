# Operator versus Reader Compatibility

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

Camp III proves experimentally that **operator action correspondence and reader execution compatibility are doubly dissociated responsibilities** across frozen neural hosts:

1. **Operator Action WITHOUT Reader Compatibility (`G05` & `G06`):**
   - `G05_Orth_Gauge_Both` preserves exact matrix roundtrip conservation (`state_cycle = 0.0`) and reduces held-out `P` residual to `0.341 / 0.328` (and action RMS error to `0.481–0.516`), **yet** misses $A_R T = A_D$ by `137.6% / 125.5%` full Frobenius norm, degrading execution accuracy to `0.4150` (`-13 to -19 pp` below donor).
2. **Reader Compatibility WITHOUT Operator Action (`G09_Reader_Bridge`):**
   - `G09` solves $A_R p_0 + c_R = A_D p_D + c_D$ cleanly (`0.0` normal-equation discrepancy, `0.0–0.008 TV` vs donor execution), **yet** exhibits `103.6%–106.6%` operator-action RMS error on paired traces `Z` and discards `2.42–2.54` norm of nullspace state on roundtrip.
3. **Coexistence Within Norm Budget (`G10_Hybrid_Bridge`):**
   - Because $\ker(A_R)$ has dimension `246`, adding $\alpha N_R p_{\text{gauge}}$ retains `90.7%–93.1%` of the gauge-mapped nullspace component (`null_norm_kept = 2.26–2.31`, cutting gauge distance by `0.93–1.00`) while keeping `G09`'s exact execution (`<= 2.98e-7` prob diff).
