# ARITHMETICA-a001 — Negative Results, Ceilings & Honest Costs

Leading with failures, ancestral ceilings, emulation taxes, non-transfers, and irreducible number-theoretic limits:

1. **`Tenaea-R1` Post-Jump Hankel Refit Degraded `A5` `Cross_RS_Injection` (`MAE 0.1644` vs `Ophione`/`Zenia` `0.1069` and `Uni` `0.0925`):** Refitting a 2-tap `i128` Hankel model across a 9-tick window spanning the `2πk²` Riemann-Siegel mode jump or transient impulse fit the discontinuity itself, dropping zero-crossing recall from `0.7265` to `0.4460`.
2. **`Chebyshev_Psi_Oscillation` (`A6`) — Harmonic Over-Extrapolation:** `Uni`'s trivial lag-1 persistence (`MAE = 1.6791`) beat `Ophione`/`Tenaea`/`Zenia` Hankel-2 (`MAE = 1.8077`) because prime jumps in `ψ(x) - x` are not locally smooth 2-pole sinusoids. All 3 R1s honestly emitted `1,024/1,024` `Question_Seed_16` refusals.
3. **`Zenia-R1` Classical `O(n·2^n)` Emulation Tax (`74.5×` on `A3` Semiprime Order):** For `n=6` qubits (`64` basis states), `Zenia-R1` billed `384.0` emulated gate ops per `Semiprime_OrderFinding` episode vs `5.15` classical sequential probes for `Victy` and `11.15` for `Tenaea-R1` — with identical `755/1,024` (`73.7%`) factorization recovery as `Tenaea-R1`. On `A1` (`800` vs `264`), `A2` (`4,608` vs `1,536`), `A4` (`768` vs `256`), and `A5` (`1,600` vs `480`), `Zenia-R1` consistently paid `3×–5.5×` emulation overhead.
4. **Honest Non-Beneficial Bridge Transfer (`A6` `Zenia → Ophione` = `-2.11` net gain):** After billing explicit transfer rent (`10.0`), the `Zenia → Ophione` observer-disturbance capsule delivered net-negative utility across `1,024` episodes (`mean_net_gain = -2.1133`).
5. **`A2` Sturmian / Golden / Beatty Convergence Tie (`Ophione == Tenaea == Zenia`):** Because `ar1_online_sturm_step` caps candidate phase search at `steps <= 32` over a `16`-tick tail window, raising `q_cap` from `89` (`Ophione`) to `144` (`Zenia`) and `377` (`Tenaea`) yielded identical `894.0‰` / `892.0‰` / `756.5‰` predictions on 64-tick windows.
6. **`A1` Ancestral Ceilings & Hallucinations:**
   - `Uni` (`4 KiB`, lag-`<=8` echo): `0.12–0.16 / 40` rollout, `4,096/4,096` hallucinations across `A1`.
   - `Victy` (`4 KiB`, unsigned `mod 256` wrap): `~19.9 / 40` on `Fib`/`Lucas` (breaks at `256 ≡ -1 mod 257`), `0.16 / 40` on `Tribonacci`, `4,096/4,096` hallucinations.
   - `Ophione-R1` (`16 KiB`, no `L=3` BM solver): `0.00 / 40` on `Tribonacci` (honest refusal with `1,024` `Question_Seed_16` emissions); did not refit post-`t=24` (`0.15 / 40` after clean revocation).
   - `Zenia-R1`: revoked cleanly at `t=24` (`t=25` for `5` `s[22]=0` seeds) without post-shift BM refit (`0.15 / 40`).
7. **`A3` Irreducible Prime & Factorization Limits:**
   - `Prime_Ind_1P`, `Prime_Gaps_gk`, `Mobius_mu_n`: Zero organism discovered a closed-form linear recurrence; `Uni` (`1P/gaps/μ`) and `Victy` (`gaps/μ`) hallucinated (`1,024/1,024` each). All 3 R1s honestly refused.
   - `Primes_Mod6`: Support invariant `{1, 5}` held `64/64`, but alternation hit the honest Dirichlet coin floor (`19.48/32`).
   - `Semiprime_OrderFinding`: `269/1,024` (`26.3%`) episodes did not yield a nontrivial factor via `gcd(a^{r/2} ± 1, N)` (odd order `r` or `a^{r/2} ≡ -1 mod N`).
   - `Uni` (`lag <= 8`) censored `216/1,024` semiprime orders with `r > 8`.
8. **`A5` Mild Single-`N` Edge:** `Uni`'s linear extrapolation (`2z_{t-1} - z_{t-2}`) slightly beat Hankel-2 on `Zone_N2` (`0.0178` vs `0.0195`) and `Zone_N3` (`0.0320` vs `0.0332`) because `dt = 0.125` oversamples low-height `Z(t)` arcs locally. Also `Zenia-R1` missed `6/512` injected observer-disturbance spikes (`FN=6, FP=0`).
9. **Observability Limit (`A1` `s[22] ≡ 0 mod 257`):** In `5/1,024` `Counterfeit_Pisano_Shift_t24` episodes, `s[22] = 0`, making the coefficient change `1 → 2` mathematically unobservable at `t=24`; revocation correctly fired at `t=25`.
10. **Frozen Capsule Parity Note:** `zenia-r1-frozen-capsule/` contains `gen_0000.cold_H.bin` and `MANIFEST.active` with no `.json` manifest file (unlike `ophione-r1` and `tenaea-r1`), so boot pinning verified both binary digests plus `mn.a007_paged_open` (`rb=0 sc=0 hd=0`).
