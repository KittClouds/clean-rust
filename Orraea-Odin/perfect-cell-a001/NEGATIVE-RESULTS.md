# PERFECT-CELL-A001 · Negative Results, Trade-offs & Honest Boundaries

1. **Honest 2-Copy Nucleus TMR Boundary (`Arena 1C`):**
   - Verified directly in `pc_nucleus_cosmic_test`: while 3-copy bitwise majority scrubs `64/64` single-copy cosmic-ray flips in 1 tick, a simultaneous flip of **2 of 3 copies at the exact same bit** defeats 3-way TMR (`nuc_2bit_limit = true`). Protecting against correlated multi-copy bit strikes requires either higher-order error-correcting codes or external provenance.
2. **B02 Shared-Blind-Spot Wall Holds Absolutely (`R11_B02 = 209 pm`, `R12_NULL = 272 pm`):**
   - When both islands share identical blind spots ($\sim_A = \sim_B$), Perfect Cell cannot exceed chance. Instead, Stage-1 + Stage-2 verify zero marginal and pairwise relevance, execute an `EXUVIA` molt (`molt = 1`), and close all gates to `0.50` open channels (sleep + brief 12-tick heartbeat sniff).
3. **Energy vs. Universal Competence Trade-off (`PERFECT_V4 Eff = 318` vs `CAPLESS_C42 Eff = 427`):**
   - On simple static environments without channel swaps, pairwise XOR couplings, Byzantine poisoning, or cosmic-ray nucleus strikes, `CAPLESS_C42` remains cheaper (`E = 1,792` vs `3,075`), though it collapses on `R6_POISON` (`171`), `R8_SWAP` (`312`), `R9_JNTXOR` (`343`), and `R10_COSMIC` (`234`), dropping its overall mean to `766 pm` vs Perfect Cell's `958 pm` (`late = 998 pm`).
4. **Transient Re-Probe Cost Under `R6_POISON`, `R7_SHIFT`, and `R8_SWAP` (`879–888 pm` overall vs `984–1000 pm` late):**
   - Because Perfect Cell prunes redundant channels down to `1.00` open channel in steady state (`E = 3,075` vs `SEMIPERF_ALL7 = 7,342`), it pays a real 24-tick exploration cost when a channel turns Byzantine or swaps before converging back to `984–1000 pm`.
5. **Higher-Order ($k \ge 3$) Parity Blind Spot & Scaling Budget Cap (`MAX_PAIR_PROBE = 6`):**
   - Stage-2 escalation checks budgeted 2nd-order pairwise XOR couplings (`O(K)` bounded to prevent $O(C^2)$ blowup). A 3-way XOR secret ($Z_1 \oplus Z_2 \oplus Z_3$) where all singles and all pairs have $V = 0$ would remain invisible to a 2-stage membrane, and scaling beyond `C = 4` channels requires randomized or tournament-budgeted pair sampling.
6. **Honest Modeling Scope & Standing:**
   - Arena 1 executes full spatial `16×16` Biphasic Gel, 13-protofilament Tubulina, RLBL Chiralia, $Q_8$ Wilson-loop, and 3-copy Nucleus kernels; Arenas 2–4 run strictly causal online discrete predictors and `PC_Scaling_Core` multi-organ quorums. Full 3D GPU spatial voxel simulation of `N = 64` organs simultaneously remains future work. Standing remains `proposed` / `HOLD` / `ai_only_self_audit` / `novelty: unassessed`.
