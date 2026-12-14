# Rung IV predictions, committed before any `73401xx` task exists

Screening used seen tasks only (`receipts/pa-screen-a002`, `receipts/pa-screen-figures.txt`). Fresh sets:
B `7340101` (192), composed B `7340102` (192), familiar A `7340103`, A compositions `7340104`. Five
histories, discovery arms `P`, `U`, `R`, two timing repeats. Times are against the library-free search.

1. Every exact confirmation returns the library-free survivors, on every task, history and arm.
2. `R exact` saves nothing on B or composed: geometric mean 0.90-1.15 on both, total 0.95-1.05.
3. `R exact` is below 1.0 on A compositions.
4. `R witness` costs at most 1.10 times `R first` on B and composed.
5. `R witness` gives no more single wrong answers than the library-free search on any set, and at most 1 new
   wrong per 192 on B and composed.
6. The search-free witness finds a competitor on at least 80% of body hits whose library-free answer is
   ambiguous, on B and on composed.
7. `R witness` correct answers are within 2 per 192 of the library-free search on B and composed.
8. `R least`: 0.45-0.65 on composed, 0.85-1.05 on B; on composed at least 2 per 192 more single wrong answers
   than `R witness`.
9. The frequency prior over the library-free answer makes more new wrong answers than it gains, on B and
   composed.
10. Single library-free answers not identified within the bound: at least 12% on B, 8% on composed, 25% on A
    compositions.
11. Certification (`R certify`) costs at least 2 times the library-free search, geometric, on B and composed.
12. With `R`'s bodies in every order, the first answer's meaning differs by order on at most 3% of B and 10%
    of composed runs; ranking over all bodies differs from the library-free answer on at least 3% of composed
    runs.
13. The deepened library-free search is below 0.90 geometric on B and composed with a total above 1.0.
14. No search or enumeration is incomplete.

No number is a qualification gate.
