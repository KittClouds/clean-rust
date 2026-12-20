# Mechanism applicability atlas

> Campaign `alpine-ettin-es-00-scale-observatory-v01` · authority **proposed** · qualification **HOLD** · review: AI-only, single agent; nothing here is human-adjudicated or independently reviewed. Timing is provisional (shared desktop host). Tables below the narrative are generated from raw data by `runs/es00_report.py`.

| Mechanism | Applies where (measured) | Dominated / blocked where | Exactness |
|---|---|---|---|
| A2 canonical fixed design | noise-free, n ≤ 128, pool ≤ 2^20: lowest J at all prices | any noise (ε = 0.1 at n ≥ 4): most observations, highest false claims | not a planner |
| R32 random-32 + exact EIG | noisy, c_o 10–100 ms; flat cost to 2^20 | noise-free (A2 better) | approximate recruiter |
| CA coordinate ascent | noisy, c_o ≈ 1 s, n ≤ 64; matches exhaustive best score | cheap observations (0.2–3 s per task planning) | approximate; matched A4 score where measured |
| A4 exhaustive EIG | pool ≤ 2^17; n ≤ 8 under noise | 2^20 (TIMEOUT), n = 12 noisy | exact one-step EIG |
| A6 learned proposal | nowhere net-positive | all measured points | approximate |
| A7 learned + exact | one seed (s32) better than R32 noise-free n ≥ 8 | A2 everywhere noise-free; CA/R32 noisy; training never amortised against A2 | approximate |
| Factored posterior | unrestricted family (exact to 2.1e6) | permutation family under noise (not exact) | exact only under independence |
| Explicit joint posterior | permutations to 3.6e6 | unrestricted family (factored equivalent and ~2000× cheaper) | exact |
| P4 memoised exact DP | A8 h ≤ 8, A16 h ≤ 4 | A16 h ≥ 8 | exact (enumerator-verified small points) |
| P2 unmemoised DP | small h only | A8 h8, A16 h8 (TIMEOUT); always ≥ P4 cost | exact |
| P5 compiled table | A ≤ 8 | A = 16 (TIMEOUT at h = 1) | exact |
| P0/P1/P3 bounded planners | complete to h = 16 | regret up to 0.18 (A16 h3); unknown beyond h = 4 | approximate |
| Local C0 planning | all m ≤ 64 | — | exact in C0 |
| Explicit joint composition | m ≤ 4 | m ≥ 8 | exact |
| Factored shared-budget DP | m ≤ 32 (B2), m ≤ 8 (B3) | m = 64 (B2), m ≥ 16 (B3) | exact |
| Frontier allocation | all m ≤ 64; regret 0 at every reference | — | approximate (not certified) |
| Lagrangian bound | valid at all points; useful only where no exact reference | everywhere an exact reference is affordable (cost 4–73 s) | valid upper bound |
| Ordinary memo inventory | all R; saves vs cold | — | exact reuse |
| Canonical memo inventory | relabel-heavy streams; amortises within ≤ 17 streams | lookup 50–70× ordinary | exact reuse (0 wrong in audit) |
| Constructive DP | all tested axes | not reached | exact by construction; enumerator-verified only at m = 1, B ≤ 2 |
