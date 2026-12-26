# CAP-HILDI-EX-NIHILO-a001 · Negative Results, Limitations & Boundaries

**Campaign:** `cap-hildi-ex-nihilo-a001`  
**Standing:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

---

## EX-NR-01 · Transient Grammar Interference During Regime Switching (`E04_S5`, `E05_S6`)

- **Measurement:** Although the evolved Ex-Nihilo champion won net blind holdout MAE on both `E04_S5` (`0.419` vs `0.566`, `289W / 621T / 107L`) and `E05_S6` (`0.208` vs `0.273`, `127W / 801T / 90L`), it lost to `Rank1_Only_CAP_G0` on `107 / 1,017` seeds of `S5` and `90 / 1,018` seeds of `S6`.
- **Mechanism:** During a mid-stream factor change, the transient residual before the obsolete `G0` atom crosses its contradiction reversal threshold (`rev_miss_thr = 8`) momentarily resembles a composite `G4` or `G5` interference pattern, causing an occasional non-`G0` birth that slightly slows clean `G0` recovery.

## EX-NR-02 · S3 Overlapping Rank-3 Still Behind Reference `CAP-POLYGENESIS` (`1.489` vs `1.388`)

- **Measurement:** On `E02_S3_Overlapping_Rank3`, Ex-Nihilo improved over `Rank1_Only` (`1.489` vs `1.545`, `126W / 876T / 15L`) and `cap-frozen` (`1.756`), but trailed Reference `CAP-POLYGENESIS-a001` (`1.388` MAE).
- **Mechanism:** Ex-Nihilo's single unified Winsorized-L2 score does not include `CAP-POLYGENESIS`'s dedicated `Clipped_Huber` objective, dual-pool rejected-candidate cache, or cooperative triple extensions.

## EX-NR-03 · Early-Pass Crystallization Hijacking (Discovered & Documented During Preflight)

- **Finding:** Before requiring `min_obs >= 5/8 * N^2` and scoring strictly by out-of-sample $\Omega_B$ MDL (`8*l1b - 4*mdl_bits`), fast low-DOF grammars (`G0`, `G4`) fired prematurely at 25–50% observation density and permanently cannibalized the residual before higher-structure grammars (`G1`, `G5`) had enough observations per row to converge (`E06`: `G0` hijacked `EX1` at `112` vs `G1`'s `0`; `E09`: `G4` hijacked `EX6` at `150` vs `G5`'s `0`).
- **Residual Limitation:** Because Ex-Nihilo waits until `62.5%` of matrix entries are observed before the first grammar tournament, its *online prequential* error during the first 60% of Pass 1 is higher than eager rank-1 crystallization, and it does not yet implement an online **grammar-upgrade replacement transaction** (atomically replacing an early `G0` atom with a superior `G1`/`G5` atom once more observations arrive).

## EX-NR-04 · Fixed Six-Grammar Basis & Dimension Bound ($N \le 64$)

- **Scope Boundary:** Ex-Nihilo uses `u64` masks (bounded to $N \le 64$, vs `CAP-POLYGENESIS`'s `Mask128` up to $N = 128$) and its grammar library contains six authored algebraic families (`G0..G5`). Any law outside this 6-grammar span (e.g., dense nonlinear S-boxes, arbitrary unstructured graph adjacencies, or higher-order tensor contractions) cannot be compressed beyond exact conservative sparse storage in $E$.

## EX-NR-05 · Narrow Gain of Aggressive Evolved Grammar Bonuses Over Clean Shannon MDL

- **Observation:** Across 110 evolved genomes (`334,142` Phase II evolutionary trials), the zero-false-birth champion `Gen2_Evolved_42` converged to `[+12, 0, 0, 0, 0, 0]` (`0.366` holdout MAE), only modestly ahead of the default zero-bonus genome `ExNihilo_All6_Default` (`[0,0,0,0,0,0]`, `0.374` holdout MAE). Once exact bit-accurate MDL lengths (`G2=36b`, `G5=56b`, `G1=120b`) and strict $\Omega_B$ scoring are calibrated, raw mathematical coding economy already handles most of the grammar arbitration cleanly.
