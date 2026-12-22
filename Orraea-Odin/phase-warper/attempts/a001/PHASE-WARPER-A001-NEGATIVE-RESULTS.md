# Project PHASE WARPER `a001` — Honest Negative Results, Hillclimb Log & Boundaries

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` / `phase-warper-a001`
- **Authority / Qualification:** `proposed` / `HOLD`

## 1. Scope Boundary (`PW-Bet-08`: `BOUNDED_MIXED`)

- The six black boxes (`Protocol`, `Dependency`, `Skew85`, `Jittered`, `Cheap`, monotone `Churn`) are synthetic opaque single-knob traces using the 6 proxy observation operators. True autonomous multi-knob intervention discovery and live Ocellus physics remain untested; `PW-Bet-08` is graded **`BOUNDED_MIXED`** per owner spec preserving Luz's `README.md` boundary.

## 2. `Churn` Recurring-Motif Hit Rate Under Random Monotone Gaps

- Inside strictly monotone `Churn`, `V4_Fiber_Peer` and `V4_Fiber_Fused` achieved only **`3 / 576`** recurring-motif hits (`cost = 117,378 / 110,466` vs `Passive_LRU = 129,024` and `V1_GCD_Peer = 138,240`) because recurring motifs carried random `dt in {1,2,3,4}` gaps, which a strict consequence-preserving key refuses to merge carelessly. The cost win over `Passive_LRU` and `V1_GCD_Peer` came from `churn_ema_q8` + split `64`-entry Tombstones blocking one-shot pollution.

## 3. Per-Suite `[ETTIN ASPECT]` Tradeoffs (`PW1-G6`)

- `Ettin_Asym_1_8` won grand total cost (**`128,918`**) and beat every static mode (`Always_Folded = 146,090`, `Always_Unfolded = 150,410`, `Always_Dormant = 172,800`), `Ettin_Sym4` (`135,215`, `5.43×` more misses), and `NoHyst_Thrash` (`129,689`, `2.14×` more misses, `3.20×` more switches).
- **Honest single-suite edges disclosed:**
  - `Order_2_Cliff_Win_Tight`: `NoHyst_Thrash` (`35,747`, `24` miss, `140` switches) edged `Ettin_Asym_1_8` (`36,209`, `24` miss, `72` switches) by `-462` raw cost.
  - `Order_3_Tight_Cliff_Win`: `Ettin_Sym4` (`32,040`, `24` miss, `24` switches) and `NoHyst_Thrash` (`32,693`, `24` miss, `88` switches) edged `Ettin_Asym_1_8` (`33,336`, `24` miss, `48` switches).
  - `Adversarial_RapidFlip_3ep`: `Always_Unfolded` (`26,570`, `0` miss) beat `Ettin_Asym_1_8` (`27,674`, `24` miss, `24` switches) on raw cost during rapid 3-episode alternation.

## 4. Real Catches & Legal Hillclimb Logged

1. **Birthday-paradox test fix (`pw_mirror.odin` / `pw_test.odin`):** Initial `avalanche_unique_low8 == 256` failed at `161` — matching textbook uniform random hashing $256(1 - e^-1) \approx 161.8$. Changed to test stride-256 keys (`i << 8`, which collapse to `1` bucket under naive `mod 256`, achieving `154 >= 140` under `mix_u64`).
2. **Pre-unification `Dependency` split (`v4_canonical_clock_sig`):** Before unifying `Exact_GCD`-scaled Sturmian traces, `Dependency` `scale=1` (`Sturmian_Exact`) and `scale=4` (`Exact_GCD`) hashed separately (`2,160` hits, `v4peer = 238,698`, `v4fused = 197,226`). Unifying `Exact_GCD`'s normalized cumulative timestamps through `sturmian_fiber_fit` (while keeping `p_scale` in the Consequence Footer and keeping uniform/`3/2`/`8/5` bits strictly disjoint) pushed `Dependency` to **`2,232 / 2,304`** (`100%` max hits) and cut grand cost by **`-3,024`** (`v4peer = 235,674`, `v4fused = 194,202`, dev hillclimb `48,945 -> 40,485`).
3. **Hillclimb parameter rejections (dev seeds `1000..1004`):** `jitter_tol = 2` (`42,105` > `40,485`) and `cheap_len_skip = 3/4` (`48,720` > `40,485`) regressed and were rejected cleanly.
