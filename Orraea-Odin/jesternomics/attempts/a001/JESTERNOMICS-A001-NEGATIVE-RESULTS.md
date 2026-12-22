# JESTERNOMICS-a001 — Negative Results, `SANK` Attempts & Honest Limits

Every failed or bounded swing is logged intact alongside wins (`proposed` / `HOLD`, AI-only self-audit).

## 1. Arena A (`HC-J04-Molt`) — What `SANK`
- **`sentinel_global` (wiping all 7 keys on 2 misses anywhere) `SANK` on EVERY mode:**
  - `repeat`: `5,979` vs `6,258` (`-279` solves, `+44.2%` work).
  - `novel`: `3,482` vs `3,566` (`-84` solves).
  - `partial_remap_1`: `5,313` vs `5,793` (`-480` solves worse than local `sentinel_molt`!).
  - `unseen_remap`: `3,476` vs `4,319` (`-843` solves!).
  - Lesson: global forgetting destroys innocent loyal key mappings; **local per-key molting** is decisively superior.
- **`sentinel_halve` & `sentinel_sticky2`:** Strictly trailed `sentinel_molt` on `remap`, `partial_remap_1`, `partial_remap_2`, and `unseen_remap` (`4,852 / 4,822` vs `4,924` on `remap`; `4,242 / 4,220` vs `4,319` on `unseen_remap`).
- **Residual limit:** `sentinel_molt` triggers harmlessly `192` times (`6` per stream during initial cold discovery) on `repeat`/`novel`/`unseen_novel`, producing `0` regression in work or solves — yet it still does not invent new books outside the supplied 7-book library.

## 2. Arena B (`HC-J03-Online`) — What `SANK` & Amortization Cost
- **`online_2tier` `SANK` at `B = 1400` (`30 / 135` vs `82 / 135` `serial_dxna`!):** Splitting `B = 1400` into two `B/2 = 700` halves pushed `DXNA` below its threshold, collapsing coverage by `-52` targets.
- **`online_ucb` trailed `online_halving` and `serial_dxna` at `B = 1400 / 2800` (`67 / 135` vs `82 / 135`):** Pure optimistic singleton exploration kept wasting trials on inferior roles during the 135-task stream.
- **Amortization caveat on `online_halving`:** Profiling on `dev[135]` consumed `91,190` / `182,190` / `364,190` probe units before locking `mask 4` (`B=700`), `mask 64` (`B=1400`), or `mask 65` (`B=2800`). Without a much longer downstream exploitation horizon, probe cost dominates. Also at `B = 700`, `online_halving` (`34`) still trails the offline pair ceiling `V_B* = 52` (`{DA, XA}`) by `18` targets.

## 3. Arena C (`HC-J02b-Exchange`) — `deep` Wall & Serial Parity
- **`deep` (`0 / 120`) remains uncracked** by both Grade II Instrument Exchange (`150 / 270`) and `Unified DXNA` (`150 / 270`).
- **Instrument extraction note:** `g2_inst` billed `692` gen + `120` exchange `AND` + `56,654` lookup + `150` verify = `57,616` (omitting `20` negligible read ops to copy already-generated depth-1 `D(a)`/`X(a, b)` vectors; even adding `+20` leaves `57,636` vs `139,020`, `2.41×` cheaper).
- **No multi-mind advantage (`JN-Bet-09 = BOUNDED_MIXED`):** `serial_eq_g2 = true` — a single serial worker using the exact same factored menu matches `150 / 270` at `57,616`. The win comes from **algebraic subspace factoring**, not multi-threading.

## 4. Arena D (`HC-J05-Causal`) — Tradeoffs & What `SANK`
- **(D1) `soft_flip` (immediate sign-flip reset) `SANK` on `joint` (`280,960` vs `258,916` `adaptive`) and single shocks `law/price/gauge` (`237k` vs `228k`):** Flipping the entire 8-entry table inverted still-valid contexts inside `law/price/gauge`, even though it accidentally excelled on `bias` (`220,544`!).
- **(D1) `burst_ow` beat `nrd` on `joint` (`246,900` vs `253,792`) with `0` stationary/bias penalty, YET lost `+4,936..+5,428` on single shocks `law/price/gauge` vs `adaptive` (`233.3k–234.0k` vs `228.1k–228.9k`).** No single D1 policy dominated both single shocks AND `joint` simultaneously — Pareto tradeoff remains open!
- **(D1) `sat_shr`:** Negligible movement (`-8 / -80 / -36` single shocks, `+36` worse on `joint`).
- **(D2) Blinded Localization `SANK` vs `d2_persistent` on total cost in 3 of 4 regimes:** Even though `d2_blind_probe_smart` crushed `d2_blind_full_reset` (`-25.4%` to `-26.3%`) and slashed `wrong` errors `59%–70%` vs `d2_persistent`, paying `probe_cost = 3` per targeted channel probe (`28k–34k` total!) exceeded the saved wrong-proposal penalty on `law` (`88,154 vs 79,732`), `stat` (`80,819 vs 61,972`), and `joint` (`96,667 vs 79,864`). It beat `d2_persistent` outright only on `bias` (`88,298 vs 100,564`).

## 5. Open Boundaries (`JN-Bet-10 = BOUNDED_MIXED`)
- `JESTERNOMICS-a001` does **not** establish multi-mind necessity over a matched single-mind serial rival (`JN-Bet-09`).
- `J-06` (relational composition grammar discovery beyond fixed 24-perm role templates), `J-07` (genuine geometry/THIST-assisted opaque-token Lights-Out transfer), and virgin-anatomy transplantation remain scoped for `JESTERNOMICS-a002`.
