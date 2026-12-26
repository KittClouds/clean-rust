# `HOLOTSUGI-AEGIS` (`a001`) — Negative Results, Limits & Honest Boundaries

1. **`RAW_1024` cannot detect a legal Rule-150 codeword swap (`8/8` fooled):**
   - Any unauthenticated linear code has `broken == 0` when an adversary XORs a legal codeword (such as a `45,568`-bit single-bit Rule-150 shift). `RAW_1024` keeps full XOR superposition (`add_1024`), whereas **`AEGIS_SEAL_96B`** (`8/8` caught, $2^{-256}$ bound) and **`KERDOCK_20`** (`8/8` caught) trade raw XOR superposition for tamper detection.

2. **`wt(e_0) = 45,568` (`8.69%`) is an UPPER bound on `RAW_1024` minimum distance, NOT an exhaustive proof:**
   - Exact distance of Rule-150 sheets is exhaustively proved only up to `32 × 16` (`2^{32}` codewords in `holotsugi-scale`). For `1024 × 512` (`2^{1024}` codewords), `wt(e_0) = 45,568` is an exact upper bound; **only `PLOTKIN_50_RM10` has an exhaustively proved `1024 × 512` minimum distance (`d = 262,144 = 50.00%` exact across all `2,047` nonzero codewords)**.

3. **Sharp cliffs of local `Dyadic-T` healing on `1024 × 512` (`J = 36`):**
   - Random erasures hit a razor-sharp cliff between **`95%`** (`4/4` healed, `498,073` lost) and **`96%`** (`0/4`, `503,316` lost; Shannon BEC ceiling `99.80%`).
   - Random bit-flips hit a razor-sharp cliff between **`35%`** (`4/4` healed, `183,500` wrong) and **`36%`** (`0/4`, `188,743` wrong; Shannon BSC ceiling `~47.5%`). All above-cliff trials failed closed cleanly (`0` silent miscorrections).

4. **`KERDOCK_20` Stage 2 at `40%` random flips (`3/4` recovered, `1/4` refused, `0` miscorrections):**
   - Stage 2 generates its top-32 candidate list strictly from Row 0 (`1,024` bits) via `512`-coset live `walshveil` FWHT before full-sheet verification. At `40%` flips, Row-0 SNR (`6.4 sigma`) against `2^{20}` codewords occasionally misses the top-32 cutoff; the `4,096`-cell full-sheet margin guard cleanly refused `.REFUSED_AMBIGUOUS` with `0` silent miscorrections. Extending Stage 2 to multi-row candidate seeding or `RM(2, 10)` majority-logic decoding is a clean future follow-up.

5. **Workspace footprint:**
   - While each `Sheet_1024` is `64 KiB` (`65,536 B`), the zero-heap bit-parallel `Mend_Scratch` workspace is `~1.0 MiB` (`2 × 384 KiB` bit-plane counters + `5 × 64 KiB` scratch sheets) and must be caller/static allocated (never placed on a small thread stack).

6. **Novelty:** `unassessed` (no literature-wide novelty claim; `RM(1, m)` anti-period preservation under shift-equivariant odd-tap Rule 150 and Frobenius `Dyadic-T` are elementary algebraic consequences).
