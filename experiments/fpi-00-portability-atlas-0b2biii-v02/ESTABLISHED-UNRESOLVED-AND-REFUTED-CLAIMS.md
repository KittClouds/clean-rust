# Established, Unresolved, and Refuted Claims

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`  
**Qualification:** `HOLD`

## 1. Established Claims (Verified by Independent Reconstruction & 10/10 Verifier)

1. **Decision B (`G09 Reader Bridge`):** Exact minimum-norm linear reader compilation reproduces donor probabilities on admissible cross-seed transfers to `<= 3.3e-7` (`0.0 TV` on `04->05 Pop_C_Gn` at `100%` coverage; `0.0080 TV` at `97.8%` coverage on `05->04`) across both K and strict novel G1 rules and bidirectional `Pop B` causal controls (`+0.286 / +0.211` `PK_Incompat` margin). Verified independently via 10x10 normal equations (`0.0` matrix discrepancy).
2. **Decision C (`G10 Hybrid Bridge`):** Preserves `100%` of `G09` execution fidelity (`<= 2.98e-7` prob diff) while retaining `90.7%–93.1%` (`2.26–2.31` Frobenius norm) of gauge-aligned nullspace structure inside `||P||_F <= 4.0`.
3. **Decision E (`G13 Portable Soft`):** `60 B` (`R-Soft`) + `36 B` (`G1`) outperforms matrix alignment with `100%` coverage (`0.6110 / 0.5492`) and zero core checkpoint overhead.
4. **Decision F (Partial Portability Envelope):** Norm ceiling `||p_0||_2 <= 4.0` causes measured `2.2%–5.6%` rejections (`2/89` `05->04 Pop_C_Gn`, `7/216` `04->05 Pop_C_K`).
5. **Low-Rank Functional Core:** `10`-dim reader row space carries `30.2%–37.4%` of $P$'s squared Frobenius energy (`62.6%–69.8%` lies in $\ker(A_s)$); rank `2–4` SVD captures `>= 99%` of native predictions.
6. **Zero Leakage & Full Custody:** `0` fits, `0` checkpoint mutations, `54 DEV_CONFIRM` untouched, `50.6407 / 1,800.0` CPU-s.

## 2. Refuted Claims

1. **Decision A (Cross-Seed Orthogonal Operator Transport — REFUTED):** `G05`/`G06` fail Screen S2 (`-13 to -21 pp` acc loss) and Screen S4 (`48%–52%` action RMS error > `0.10`), driven by `0.7138 / 0.6988` sample Gram divergence.
2. **Decision D (Raw Cross-Seed Compatibility — REFUTED):** `G01` collapses to `0.321–0.350` acc (`PK_Incompat` margin `-0.0009 / +0.0013`).
3. **Condition-Bounded `GL(16)` Operator Rescue — REFUTED (`G07`):** Explodes to `cond_out = 3.47M / 6.42M` on `eff_rank ~ 3.8` `E_post`.
4. **Vectorized Ridge Rescue — REFUTED (`G08`):** `66,048` params fail reader compat (`15.83 / 13.40`) and lag `G09` by `11–18 pp`.
5. **Economic Advantage Over Exact `GF(3)` — REFUTED:** Exact symbolic Gaussian elimination hits `1.0000` in `0.0781 s` (`30 B`).

## 3. Explicitly Unresolved / Outside Scope

- Whether `G10` Hybrid's retained nullspace enables faster or cleaner **`H1` continued learning** than `G09` min-norm compilation.
- Cross-architecture unequal-width portability (`III-X`), lawful experience retraction (`III-H2`), and active dual-function coexistence (`III-C`).
- Semantic / natural-language transfer (not tested by modular GF(3) arithmetic).
