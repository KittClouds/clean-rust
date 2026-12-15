# CA-2R Counterexample & Topological Boundary Ledger

- **CX-R1 Cumulative Oracle Conditioning Collapse (`k=100, s=0.001`):** Adjacent oracle `M2` median `cond = 100.0` vs cumulative oracle `C2` median `cond = 30244.0`, producing uncapped median `relF` `0.03584` vs `16.46147`.
- **CX-R2 Missing `C0` Gauge Contrast (`R2.5`):** `M2, M3` remain exact (`relF <= 1e-10`) from `C1, C2, C3` alone in `CUMULATIVE_PRODUCT`, unlike unanchored `ADJACENT_FACTOR` chains.
- **CX-R3 Competent Donor -> Incompetent Recipient:** Even with corrected standalone metric `H[i-1] vs M[i-1]`, `816` noisy transitions with `donor relF <= 0.10` fail recipient full competence (`826` already fail under oracle `M[i-1]`).
- **CX-R4 Certificate Conservatism (`F5` vs `F4`/`F2`):** Strictly certified `F5` sacrifices empirical competence at moderate noise (`k=30, s=0.001`) by deferring when worst-case spectral radius `> 0.10`.
- **CX-R5 Noncommuting Order Sensitivity:** `M1 M0 != M0 M1` (`diff=1.000`); cross-topology bridge injection rejected with `TOPOLOGY_MISMATCH`.
