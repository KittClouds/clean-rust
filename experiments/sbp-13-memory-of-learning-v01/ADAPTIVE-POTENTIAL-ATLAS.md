# THE ADAPTIVE POTENTIAL ATLAS (`Stage A · SBP-13`)

- **Gate A (Exact Adaptive References `<= 1e-10`):** `PASS=True`.
- **A0 Reserve & Viability:** Flexible `6/6` online; Specialized `6/6` offline vs `5/6` online (`C` first creates bottleneck unless 1 relocation restores `6/6`); Locked `0/6`; Hidden Goal Twins `0.5000`.
- **A1 Equivalence vs Trainability:** `S1=(1,0,0)` & `S2=(1,0,1)` match (`f=x1`), yet GD `lr=0.10` leaves `S1` at `0.0` while `S2` reaches `0.9340`; resetting `c=1` restores `S1` to `0.9340`.
- **A2 Rational Continuation Quotients:** `k={1, 10, 100}` contradict `(1,-1)` to `0.0000`, `0.8181818`, `0.9801980`; behavioral classes expand `H0=6 -> H1=10 -> H2=10` (`10` with retraction).
- **A4 Unexcited Decay (`lam=0.95`):** `T=100` shrinks `G22` to `0.5921`, causing `x=e2, y=-1` to flip prediction `-0.256240` vs protected `0.980198`.
- **A5 GF(2)^4 Optimal Retention:** `16,264` subsets verified; at `k=8`, `3375/6435` guarantee 1-error correction and exactly `15` affine hyperplanes hit `d_min=4`.
