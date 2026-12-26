# PANTHEON-ALKAHEST-a017 · SYMBIOSIS — Negative Results & Boundaries

1. **Pairwise screening is completely blind to pure third-order synergy.**
   On `V_triple`, every singleton and every pairwise Möbius coefficient is identically `0` while `m({0,1,2}) = +100`.
2. **Greedy individual utility selection causes total mechanistic extinction.**
   Singleton scores are `0` for all 3 laws, so individual selection evicts all 3 (`indiv_kept = 0`) and suffers `2/2` famine extinctions in native Odin (`indiv_extinct = 2`).
3. **Every proper subset of `{L1, L2, L3}` fails the executed BFS task.**
   `∅`, `{L1, L2}`, `{L1, L3}`, and `{L2, L3}` all fail to reach `(X26, R3)`.
4. **Synthetic vs. executed separation.**
   `MOBIUS-WITNESSES.json` holds synthetic exact mathematical fixtures; `COMPLEX-CERTIFICATION.json` and Odin `exec_rewrite_task` hold executed rewrite normalizations.
5. **Initial Python test-table fix.**
   Sign-reversal table initially had `V({0,1,2}) = 30` (interaction `0`), corrected to `V({0,1,2}) = 0` (interaction `-30`).
