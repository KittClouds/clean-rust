# 15B-v2 Negative Results, Limits & Preserved Gaps (`15B-v2-a001`)

- **Campaign:** `LG-C01 / 15B-v2 (Seam 3 Parity Repair)`
- **Qualification:** **`HOLD`** (`15B-omega` remains `HOLD`)

Every negative result, partial-guard truncation, and external gap observed in `15B-v2` is preserved below:

1. **Epoch Cap Truncation (`6/10` Epochs Completed):**
   - `arc_hybrid_v2_rs` completed `6/10` planned epochs (`epochs 1–2` static warmup, `epochs 3–6` `50%` dynamic-oracle exploration; `18.94–22.53 s/epoch`) before hitting the `155 s` training CPU guard (`167.61 s` cumulative at fit end) to reserve budget for all downstream evaluations (`252.25 s` total main-run CPU).
   - Transition mistakes dropped `57,518 -> 36,987` (static) and `62,665 -> 41,504` (50% dynamic exploration) and had not yet plateaued.

2. **Downward-Monotone Natural Logic Precision Drop & Missing WordNet:**
   - Adding dependency-subtree polarity projection raised MED coverage from `6.58%` (`79/1,200`) to **`47.83%` (`574/1,200`)** and downward-monotone decisions from `2` (`0/2`) to **`432` (`322/432 = 0.7454`)**, and raised FraCaS coverage from `7.61%` (`14/184`) to **`15.76%` (`29/184`, `22/29 = 0.7586`)**.
   - **Cost:** MED accuracy-given-decision dropped from `0.9620` (`76/79`) to **`0.7613` (`437/574`)**, with **`50/299` wrong entailment calls** (`entailment_precision = 0.8328`, vs `1/40` in `15B-rs`), and `FraCaS` had `5/20` wrong entailment calls (`entailment_precision = 0.7500`). Non-monotone MED items scored `2/8`.
   - **Root causes:** (a) naive subtree polarity flipping (`flip_subtree`) mis-scopes embedded clauses, `comparative`/`if` structures, and multi-quantifier interactions; (b) **WordNet was unavailable locally** (`nltk`/`wn` not installed), leaving `227/1,200` MED items and `11/184` FraCaS items at `?|NO_LEX_ORDER`.

3. **Raw-Text Tokenization & Robust-Arc Imperfections:**
   - `ud_tokenize` improved exact sentence alignment (`0.7611 -> 0.8201` EWT dev, `0.8629 -> 0.9124` GUM dev), yet **`360/2,001` EWT dev** and **`138/1,575` GUM dev** sentences still failed exact UD tokenization alignment, pulling whole-dev conservative lower bounds down to `0.5894/0.5593` (EWT) and `0.6397/0.6100` (GUM).
   - Gold-tree `robust_arc_precision_LAS` improved to `0.8048` (EWT dev) / `0.7722` (GUM dev), still leaving `~20%` of robust-certified arcs labeled-incorrect.

4. **WSC273 & Unavailable Benchmarks:**
   - **WSC273:** unchanged at `10/273` (`3.66%`) decisive and `5/10` (`0.5000`) accuracy (number + tiny gender lexicon only).
   - **SyntaxGym (`3,304`) & Marvin–Linzen (`3,000`):** `100%` beam completeness (`3/n = 0.000908` and `0.00100`); structural parse coverage/margins only, **not** official LM-surprisal accuracy.
   - **Luz's 10-seam gauntlet:** `UNAVAILABLE_LOCALLY_NOT_TRANSFERRED`.
