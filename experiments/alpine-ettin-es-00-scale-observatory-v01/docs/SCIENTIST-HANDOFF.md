# Scientist handoff: ES-00 The Scale Observatory

> Campaign `alpine-ettin-es-00-scale-observatory-v01` · authority **proposed** · qualification **HOLD** · review: AI-only, single agent; nothing here is human-adjudicated or independently reviewed. Timing is provisional (shared desktop host). Tables below the narrative are generated from raw data by `runs/es00_report.py`.

Answers below are bounded by the measured ranges. "Not observed" means not executed, not refuted. No answer is an architecture proposal.

1. **Explicit joint inference becomes impractical at** ~1e6–2e6 hypotheses for a per-observation budget of 0.1 s (crossing between 1.2e5 and
   2.1e6; 0.28 s/obs and ~1 GiB at 2.1e6). Permutations stay feasible to 3.6e6 at 0.7 s/obs.
2. **The factored posterior stays exact** for the unrestricted map family at every arity tested (to 2.1e6), and for independent components.
3. **Joint constraints become consequential** in the permutation family under noise (factored |Δ| up to 0.97) and under evidence coupling (G).
4. **Candidate scoring dominates** exhaustive acquisition above ~2^14 candidates (A4 > 1 s per task between 2^14 and 2^17; TIMEOUT at 2^20).
5. **Random-32 stays competitive** at 2^20 (flat cost, all tasks solved) and under noise at n = 128 (15.3 obs vs CA 14.5).
6. **Coordinate ascent stays competitive** on observations (matches exhaustive best; best under noise), but costs 0.06–0.22 s per decision at n = 128.
7. **The rejected learned proposal does not become economically useful** (H3 not supported). One A7 seed beats R32, but never the strongest comparator.
8. **Exact foresight becomes unaffordable** between h = 4 and h = 8 at A = 16 (P4 2.2 s → TIMEOUT), and after h = 8 at A = 8 for unmemoised P2.
9. **Bounded planning regret** where measurable: 0 at h ≤ 2, up to 0.18 mean (0.275 max) at h = 3, falling at h = 4–8; unknown beyond A16 h4.
10. **Memoization delays the boundary meaningfully:** ~7× at A16 h4 and from P2-TIMEOUT to 0.25 s at A8 h8.
11. **Canonical reuse beats ordinary** on stream total at every R (0.8–1.6 s / 2000 queries) when relabellings are 30 % of the stream. Its lookup is 50–70× slower.
12. **The C0 coordination penalty grows with m:** 11× (m = 2) → 18,600× (m = 4) → TIMEOUT (m = 8).
13. **Coupling structures:** cost is governed by component count. Chains, disjoint pairs and cycles cause factored regret; stars and dense graphs did not.
14. **Local value frontiers remained exact** at every point with a reference (m ≤ 32 B2, m ≤ 8 B3, additive and multiplicative).
15. **Adaptive coordination justified its overhead nowhere** in the measured territories.
16. **Valid resource bounds became economically beneficial nowhere** measured. They are informative only where exact references were unaffordable.
17. **Persistent inventory:** lookup stays flat with R (ordinary ~25 µs; canonical 1.1–1.9 ms). Restoration costs 0.16–0.78 s per ≤ 64 artifacts plus 5–26 ms revalidation.
18. **Maintenance did not defeat amortization** in any tested configuration (not observed).
19. **Robust under memory pressure:** local/frontier/factored-posterior/R32/A2/constructive DP (< 20 MiB to ~1.4 GiB, mostly interpreter and torch). Fragile: explicit joint
    composition, P4 at A16, the H R = 16384 inventory, and the multiplicative factored DP (stopped at 1024 MiB).
20. **Constructive engine scaling:** memo ~3^m in components, linear in budget, saturating in depth and actions. DP ≤ 0.12 s. Greedy regret up to 1.5.
21. **Stable negative findings:** learned proposal rejected (AE-03); coordination penalty in C0 (AE-04R, now stronger); exhaustive acquisition not needed noise-free.
22. **Scale-dependent negative findings:** the C0 penalty's magnitude (38× was one point on a combinatorial curve). The "fixed design suffices" finding depends on noise, not scale.
23. **Unexpected crossovers:** bounded-planner regret is non-monotone in h; the sparse chain graph gave larger factored regret than the dense graph; fresh-query canonical
    hits appear at large R.
24. **Unnecessary even at substantial scale:** exhaustive EIG (noise-free), explicit joint composition in C0, the Lagrangian bound as a stopping rule, learned proposals,
    and P2 (dominated by P4).
25. **Unresolved responsibilities worth future investigation:** the H × A interaction; reuse-frequency × inventory; exact mechanisms that exploit coupling
    structure (not admitted here); noise-level sweeps between 0 and 0.1 for the fixed-design boundary; regret certification for bounded planners beyond A16 h4.

**Provenance.** Single AI agent (Claude, Opus 5.5 session). Review is AI-only. Qualification HOLD, authority proposed. Git changes uncommitted.
