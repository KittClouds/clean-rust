# JESTERNOMICS-a002 — Negative Results, `SANK` Swings & Honest Boundaries

Every missed threshold, `SANK` candidate, and open limitation logged verbatim (`proposed` / `HOLD`, AI-only self-audit).

## 1. `JN2-Bet-06` = `BOUNDED_MIXED`: `Real_Geom_Cluster` Missed the `>= 20%` Threshold
- Base bank (`62000..62031`): `Real = 279` vs `Blind = 313` (**`-10.9%`**) and `Shuffled = 323` (**`-13.6%`**).
- Untouched holdout bank: `Real = 272` vs `Blind = 337` (**`-19.3%`**) and `Shuffled = 335` (**`-18.8%`**).
- **Why:** In both banks, every record draws `t` from boundary points `[lo-1, lo, hi-1, hi]`, so even `Blind_Stream` converges quickly (`~9.8–10.5` labels/world). Seeds and `Z^6` cluster geometry were **not** retuned post-hoc to force `20.0%`. Crucially, Lights-Out safety passed `100%` (`0 / 9,600` errors, `0` false auth, `19,200 / 19,200` abstentions on both banks).

## 2. Arena C (`HC-LittleWarper-General`) — `deep_v2` Hit the `41`-Fragment Ceiling (`0 / 120`, `0 / 60`)
- **`dv2_mask` (`(((a^b)&c) ^ (D(d)&e)) & D2(a)`):** `0 / 120` solved (`dv2_comp = 0 / 120`). Even though the autonomous guard filter finds `D2(a)` cleanly, the inner factor `((a ^ b) & c)` is **not** inside the `41`-fragment `r2_frags` pool (`atoms`, `a & b`, `D(a) & b`).
- **`dv2_lit` (`((a^b)&c) ^ ((d&e)&D2(a))`):** `0 / 60` solved — honestly demonstrates the boundary where a target is **not** divisible by a single `AND`-mask guard (`(F & ~D2(a)) != 0`).
- **Word-0 prefilter accounting note:** `fast_word0_filter_ops = 33,000 == base_filter_ops = 33,000` because our coarse counter billed `1` op per candidate guard tested instead of per-word (`1` vs `512` words); wall-time savings are real, op-count savings require a per-word counter in future work.

## 3. Arena B (`HC-ShockEcho-Adaptive`) — Full-CPU Bookkeeping Tax
- Adding exact `full_cpu_cost` bookkeeping (`3,033–7,339` ops/32-stream bank) keeps `blind_hitset_v2` winning on `joint` (`156,442 vs 171,666` `burst_orig` on holdout) and `bias` (`142,770 vs 145,830`), while paying `+4.4%–+7.2%` total CPU cost on `law/price/gauge/stationary` over `burst_orig` (which skips oscillation/dependency bookkeeping).
- `h16` (adaptive horizon `8 -> 16`) produced identical scores to `blind_hitset_v2` across all `7` holdout regimes (no `9..16`-tick gap occurred in the 480-step streams).
- `ema` beat `blind_hitset_v2` on `bias` (`-3,508`) and `joint` (`-2,121`) while adding `+659..+2,049` on `law/price/gauge`.

## 4. Arena A (`HC-EighthChair-B700`) — Remaining Gap to `V_B* = 96`
- `factored7` beat `Single_DXNA (66)` on holdout at `B = 700` (**`67.43`**), yet still sits `28.57` targets below the offline `{DA, XA}` ceiling (`96`).
- `laplace` **`SANK`** at `B = 700` (`54.25` vs `66` `Single_DXNA`) even though it won `B = 1400` (`132.50`) and `B = 2800` (`137.25 = 91.5%`). No single zero-probe governor dominated all three budgets simultaneously.

## 5. Arena D (`HC-Foreign-Noise`) — Sample-Cost Price of Noise Tolerance
- Under 1-bit label noise, exact elimination collapsed (`1,544` errors / `5,392` unknown on `J-06+`; `302` wrong / `123` false auth on `J-07+`).
- `tol1` (`mismatch <= 1`) restored **`0` errors** on both worlds, at the honest price of **`1.8×–3.6×` more labeled examples** (`1,432 vs 789` on `J-06+`; `992 vs 272` on `J-07+`).

## 6. Trial 5 Caveat & Open Pre-ABYSS Boundaries (`JN2-Bet-09/10 = BOUNDED_MIXED`)
- `D1_Scholar` still beat `D0_Virgin` (`328,244 vs 341,605`) because `shock_oracle_id` even on a wrong channel permutation still beat `burst_orig` on `joint` catastrophe; `D2_Artificer` (`325,920`) and `D3_Seeker` (`325,130`) decisively beat both.
- **No multi-mind advantage (`JN2-Bet-09 = BOUNDED_MIXED`):** `serial_eq_lw = true`, `serial_eq_chair = true` — matched single-mind serial rivals tie every algorithmic gain.
- **Pre-ABYSS boundary (`JN2-Bet-10 = BOUNDED_MIXED`):** Jesternomics Milestones I & II (`The Living Court` + `The Foreign Kingdom`) are complete; live raw neural weight-space exploration (`ÆON · ABYSS`, Age I) and continuous streams (`FIRMAMENT`, `RIVER`) remain unexecuted.
