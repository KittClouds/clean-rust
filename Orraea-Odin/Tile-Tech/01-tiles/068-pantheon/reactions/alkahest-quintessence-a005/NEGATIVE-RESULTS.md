# QUINTESSENCE-a005 · First-Class Negative & Boundary Results

1. **Initial LLVM Loop-Hoisting Artifact (Caught & Fixed):** In the first native timing run, Odin/LLVM folded `eval_blade` inside the tight loop (`blade_ns = 0..100 ns`). Fixed by adding a non-foldable `sink` printout so all reported `33.3x–107.7x` speedups reflect real non-DCE'd native execution.
2. **Contraction-Rank Counterexample (`G11`):** Higher contraction rank (`k3 = 7` for `l * q`) can have *lower* gate complexity than lower rank (`k3 = 6` for 2 disjoint 3-blades).
3. **Black-Box Acquisition Wall:** Complete degree-3 black-box acquisition grows as `O(n^3)` (`2,796,417` queries at `n = 256`; see `AZOTH-ERRATUM.md`).
4. **Scope Boundary:** Cubic Boolean forms only; no RH proof claims, no donor modifications, `ai_only_self_audit`.
