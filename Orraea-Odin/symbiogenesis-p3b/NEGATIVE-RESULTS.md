# `SYMBIOGENESIS-P3B` — Negative Results & Honest Limits

1. **`PALINDROMIA` alone CANNOT detect `FOREIGN 32×32` valid-codeword replacement (`0/16` across all 3 rules):**
   - Although `P3B-3` initially hypothesized rewinding might catch `FOREIGN 32×32` swaps, our `FOREIGN` donor was constructed from a distinct **valid** canonical origin (`for_idx = idx + 137`, inside `VAULT_4X4`, `mass == 8`) evolved `T=16` ticks. Rewinding a valid evolved donor lands cleanly inside `VAULT_4X4` with `mass == 8` — so `PALINDROMIA` has **zero** way to distinguish it from the true origin without an external identity check (`QST-V3`, `16/16` caught!).

2. **`pal_retrodict` hits `MAX_ERASED = 14` bits (2+ open bytes) cleanly and refuses:**
   - Because each erased sheet cell drops `8` bits in `Planes`, **2** unhealed payload cells (`16` erased bits) exceed `pal.MAX_ERASED = 14` and return `FLAG_NOT_ENUMERATED` (`REFUSED_FIBER_OPEN`). At `ERASE_SCAT 37.5%`, `10/16` (`HPP`), `13/16` (`CRITTERS`), and `8/16` (`FEISTEL2X2`) were refused.

3. **Non-chaotic rules (`HPP`, `CRITTERS`) have weaker rewind avalanche & lower hybrid rescue than `FEISTEL2X2`:**
   - At `T=16`, a 1-bit flip only disturbs `1.38` bits (`HPP`) or `1.25` bits (`CRITTERS`) vs `125.94` bits (`FEISTEL2X2`).
   - Consequently, at `ERASE_SCAT 37.5%`, `FEISTEL2X2` rescued `8/16` (`15/15` errors caught) vs `6/16` (`4/14` caught) for `HPP` and `3/16` (`3/15` caught) for `CRITTERS` — at `54×–600×` higher `eval_cost` (`1,793` vs `33` / `3`).

4. **Ambiguous fibers (`fiber_count > 1`) occur on `CRITTERS`:**
   - `CRITTERS` produced `1` ambiguous tie each at `ERASE_SCAT 12.5%` and `25.0%` (honestly left as `REFUSED_FIBER_OPEN`, never guessed).

5. **Payload fraction note (fairness vs `symbiogenesis-p3`):**
   - `FanoOnly` on the `32 B` `Planes` payload succeeds far more often (`15–16/16` at `12.5%`) than whole-sheet exactness in `symbiogenesis-p3` (`0/8` at `12.5%`), because the `Palindromia` state occupies only `32` of `1,024` sheet cells (`3.1%`). The fair gain of `PALINDROMIA` rewind is `HYBRID - FANO_ONLY` (`+5/16`, `+6/16`, `+7/16` at `25%`; `+7/16`, `+2/16`, `+4/16` at `37.5%`; `48/48` vs `44–47/48` in Experiment C).

6. **Blind rewind (filling unknown bits with `0` instead of `pal_retrodict`) destroys the origin on `FEISTEL2X2`:**
   - Never blindly call `reverse_planes` on partially erased `FEISTEL2X2` state: `AvgBlErr = 38.75` bits @ `25%` and `121.69` bits @ `37.5%`! Always pass the `gone` mask to `pal_retrodict` and check `VAULT_4X4` + `mass == 8`.
