# PANTHEON-ALKAHEST-a018-R2 · MORPHOGENESIS — Negative Results & Boundaries

1. **Original `a018` first-producer traversal failed on `56 / 120` (`46.7%`) shuffled topologies.**
   Demonstrates concretely why backtracking (`M02`) and indexed Horn-clause closure (`M01`) are mandatory whenever competing producers or dead ends exist.
2. **Initial Python `M02` bug on multi-prerequisite diamond DAGs (caught & repaired).**
   The first draft added sibling-resolved subgoals to `active_goals`, falsely rejecting valid diamond edges (`agree = 80/120` on the `tid % 3 == 0` subset). Fixed by resolving highest unsatisfied bits against a monotonic `derived` mask (`agree = 120/120`).
3. **Greedy locally-cheap producer trap.**
   On `trap_laws`, choosing the locally cheapest producer (`cost = 1`) commits to a `100`-unit downstream prerequisite (`total = 101`), whereas backtracking finds the optimal `cost = 10` derivation.
4. **End-to-end observation acquisition dominates privileged exact metadata.**
   `C_observation_acquired` (`16 + 7 = 23`) is `3.29×` pricier than `A_exact_metadata_supplied` (`7`) (`INFORMATION-ACCOUNTING.csv`).
