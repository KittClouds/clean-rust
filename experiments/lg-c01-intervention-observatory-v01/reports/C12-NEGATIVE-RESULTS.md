# Commission 12 Negative Results, Limits & Counterexamples (`a056`–`a064`)

Every failure, overload limit, impossibility boundary, and baseline loss encountered in Commission 12 is preserved below without suppression:

1. **Missing Local Pre-Probe File (`C12-00` / `a056`):**
   - `exp_ch24_palimpsest_honing.py` was **not transferred** onto the local workstation or embedded in the fetched Ch. XXIV Notebook payloads; logged honestly as `UNAVAILABLE_LOCALLY_NOT_TRANSFERRED` without fabricating an original replacement.
2. **Stop-Word Centering Lowering Antonym Cosine (`C12-00` / `exp_ch25_vial_rabbit_and_semaphora_repro.py`):**
   - While IDF + global mean-centering cleanly collapsed `vial <-> rabbit` hubness (`+0.6310 -> -0.1124`), it also reduced `heat <-> cool` cosine (`+0.6004 -> +0.1720`), causing Ch. XXV's fixed heuristic `ling_hc > 0.25` to misclassify `heat/cool` as `OTHER` on the 14-sentence toy probe. Solved in `C12-08` (`a064`) via calibrated distributional background z-scores (`z = +17.99` -> `GROUNDED_ANTONYMS`).
3. **`PHANTASMA` Crowding & Correlated Cluster Failure (`C12-01` / `a057`):**
   - At `K=96` superposed items in `D=1024`, calibrated recall dropped to `0.3745` (`c64`: `19/60` target commits, `41/60` abstentions; `uint4`: `21/60`, `39/60` abstentions) in order to preserve `0` non-member false commits.
   - Without Residual Prototype Orthogonalization (`RPO`), raw phase retrieval collapsed completely to `0/100` (`100/100` abstentions) at cluster spreads `sigma = 0.10` and `0.03 rad`.
   - When an initial implementation attempt projected un-orthogonalized `sigma=0.03` bundles across `7` random distractors, differential SNR dropped below detectability (`2/100`, `1` wrong) — confirming Pylara's Lock requires storing/querying the normalized differential `PALIMPSEST` channel explicitly.
4. **`uint4` Resonator Slot-Only Failure (`C12-02` / `a058`):**
   - On `25` invalid canceling-slot composites containing mixed/ambiguous factor matches, the ungated `RESONATOR_SLOT_ONLY` ablation emitted **`25/25` false `CONVERGED` commitments**. Adding Pyrlar's Mandatory Composite Reconstruction Gate eliminated all false convergences (`0/25`, `RESONATOR_NONCONVERGENCE`) while incurring `3/20` extra abstentions on valid overloaded `K=3` bundles compared to ungated decoding.
5. **CTW Unpruned Footprint vs `64 KiB` Limit (`C12-04` / `a060`) & Pruned Subtree Overflow Guard:**
   - Exact depth-12 CTW on the `16,000`-step finite-sample 6-ring grew to **`4,275` nodes (`66,441 B`)**, **exceeding the `65,536 B` archive cap** by `905 B`. MDL Sleep pruning collapsed it to `143` nodes (`2,272 B`) at a small predictive NLL cost (`0.340959 -> 0.356372`).
   - An initial online continuation pass on a deserialized pruned CTW triggered `OverflowError` when expanding below already-populated pruned leaves; fixed by explicit `pruned_leaf` boundary locking and preserving subtree `log_pw` on short prefixes.
6. **Negative-Transfer Inertia & Historical Information Loss (`C12-05` / `a061`):**
   - In Regime 2 (Drifted Law), un-audited `JOINT_WITNESS` suffered **`294.0` steps** of negative-transfer adaptation lag, whereas `PALIMPSEST_00`'s `PALIMPSEST_CONFLICT` audit flushed stale carryover (`0.0` lag after reset, `0` melts).
   - In Regime 3, distinct transient prefixes (`0^16` vs `1^16`) produced **byte-identical** stationary archives (`equiv_identical_payloads = True`); recovery of dropped early history is impossible without fresh probes (`HISTORICAL_DISTINCTION_LOST => REACQUISITION_REQUIRED`).
7. **Ungoverned HD Memory & Over-Fragmentation (`C12-06` / `a062`):**
   - `B_UNGOVERNED_HD` suffered **`47` wrong commitments and `47` thermal melts** on overlapping twin regimes. `A_CRISP_VESPER` over-fragmented continuous vectors (`178` categories) while still suffering `5` melts.
   - Earlier `vigilance=0.985` tuning over-split `360` noisy 64D vectors into `360` singletons (`187,817 B > 64 KiB`), corrected to calibrated `vigilance=0.84` (`4` categories).
8. **Matched-Memory Lexical Baseline Defeat (`C12-08` / `a064`):**
   - At matched **`72,192 B`** (`512 B/word`) on the `141`-word operational pre-bridge corpus:
     - **`RANDOM_INDEXING`** achieved `vial_separation_margin = +0.2488` (`vial <-> flask = +0.1986`);
     - **`PLAIN_PPMI`** achieved `+0.1354` (`vial <-> flask = +0.1452`, `vial <-> rabbit = 0.0000`);
     - **`PHANTASMA_IDF_PACKED_UINT4`** achieved only **`+0.1070`** (`vial <-> flask = +0.0710`, `vial <-> rabbit = -0.0348`);
     - **`POSITIONAL_RI`** leaked background rabbit correlation (`+0.1397`, `margin = +0.0663`).
   - **Honest Scientific Verdict:** `IDF + mean-centering` genuinely cured `PHANTASMA`'s stop-word hubness (`+0.2787 -> -0.0348`), **yet `PHANTASMA_IDF_PACKED_UINT4` lost to both `RANDOM_INDEXING` and `PLAIN_PPMI` on raw distributional lexical proximity at matched byte cost**, likely due to Sleep `atan2` phase-only discarding magnitude weights. Commission 13 MUST retain `PLAIN_PPMI` and `RANDOM_INDEXING` as mandatory co-arms rather than assuming `PHANTASMA` dominates them.
   - Blind text reliance caused `CORPUS_TRUSTING_PARROT` to melt **`10/10`** fragile World B vessels under the Semantic Doppelgänger (`C12-08`).
