# Commission 13 Negative Results, Limits & Honest Counterexamples (`a065`–`a073`)

Every failure, baseline deficit, impossibility control, and honest limitation observed during Commission 13 is preserved without suppression:

1. **Pre-Gate B Broader Literature Pack Unstaged (`C13-00` / `a065`):**
   - Full Project Gutenberg fiction, Aesop's Fables, and historical physical-science treatises remain unstaged (`PREGATE_B_LITERATURE_UNSTAGED`). Only PSF-2.0 Python 3.13.15 stdlib docstrings (`534` files, `8,033` docstrings) and the verified 1917 `Book of Jubilees` public-domain volume were executed; modern novels under `d:\1Download` were excluded.
2. **`BASIC` Grammar Blindness, Unchallenged `Zs` Over-Generalization & Interior Blind Spot (`C13-01` / `a066`):**
   - `BASIC` unordered span extraction failed completely (`r0_V_count = 0`, `67` errors) on `"\t "` vs `" \t"`.
   - Class-level `ORDERED` features failed to distinguish `'\t\t\t'` from `'\t\t\x85\t'` (`ord_collision = True`) until `UNIVERSAL` added interior `ANY_NON_ASCII` / `ACC_NON_ASCII_Cc`.
   - Unchallenged top-1 promotion `['P', '', 'FCZs']` passed all training rows yet suffered `27` errors on the expanded Unicode bank and `1,984` needless blocks on the `3,600`-case hinge matrix until counterfactual query `'\xa0999'` eliminated `Zs`.
3. **`Dreamer` Support-Floor Suppression, Adversary Parity Failure & Shuffled Context (`C13-02` / `a067`):**
   - Setting `min_support = 8` caused `Dreamer` (`1,930.7 B`) to discard **`24/24` (`0/24` retained)** `n=1` rare singletons; `Minimalist` dropped to `32.26%` structural coverage (`0/24` rare); `Hybrid_RareQuota` retained `24/24` (`100%` struct coverage in `2,812.8 B`).
   - Adversarial parity remains intractable cleanly without raw parity features preserved (`Minimalist/Dreamer` stuck at `67.84%`).
   - Impossible-history reduced archives produced identical bytes for `' 0'` and `'0 '` (`impossible_identical_bytes = True`, `0` false seals).
4. **Shared-Fault Distance Collapse Under Common Upstream Fault (`C13-03` / `a068`):**
   - Although single-block channel coding corrected **`18/18`** isolated faults (`d_fault = 3 > 2`), introducing a common upstream `strip()` fault collapsed $d_{\text{fault}}$ to **`1 <= 2e + s`** (`FAULT_DISTANCE_INSUFFICIENT => WITHHOLD_GUARANTEE`) and caused misdecoding on raw observations.
5. **Single-Shard `Load=32` Crowding Cliff & Workspace Cost (`C13-04` / `a069`):**
   - Unsharded `512 B` `SINGLE_SHARD_PHANTASMA` dropped from `128/128 (Load=4)` and `120/128 (Load=16)` down to **`54/128` (`42.19%`)** at `Load=32` under `25%` coordinate noise.
   - `POSITIONAL_RI` matched `128/128` at `Load=32` but consumed `135,168 B` float32 workspace (`> 2x` the `64 KiB` Core ceiling vs `Sharded PHANTASMA-01`'s `127/128` in `18,000 B`). `FLAT_UNORDERED_RI` suffered `1,024/1,024` role-reversal collisions.
6. **Low Real-Corpus Positional-RI Recall & Unvectorized Loop Hotspot (`C13-05` / `a070`):**
   - Across `10` technical/literary probes over the real `6,500`-word Lexical Store (`4,585,634 B <= 8 MiB`), distributional Positional-RI achieved only `recall@1 = 2/10` (`recall@5 = recall@20 = 3/10`); pairs like `"read" <-> "write"` and `"day" <-> "night"` fell outside top-20 neighbors in the mixed stdlib+literature stream.
   - Testing `"encodings"` initially produced a false test error because plural `"encodings"` was already in the 6,500-word stdlib vocabulary (switched to genuinely unseen `"socketwise"`). Unvectorized per-token `np.roll` accumulation also cost `122.59 s` before `shifted_basis` vectorization cut it to `36.61 s`.
7. **Held-Out Bifocal Coding Overhead Exceeds Ideal CTW Savings at `32 KiB` (`C13-06` / `a071`):**
   - Confirming Luz's Ch. XXVI caution, charging full model tables, chunk framing, and non-ASCII fallback side info eliminated the ideal lower-bound coding advantage at `32,768 B` held-out scale:
     - Held-out Python stdlib docstrings: **`-0.391%`** (`flat 151,148.27` bits vs `bifocal 151,739.40` bits);
     - Held-out 1917 *Book of Jubilees*: **`-0.913%`** (`flat 133,389.03` bits vs `bifocal 134,606.87` bits).
   - Meanwhile, **`ECHO-00`** closed-loop release checking held **`0` unsupported assertions** with **`64/64` (`100%`)** answerable coverage and blocked `'A' + '\u030A' -> 'Å'`.
8. **Python Hotspot Dominance (`C13-08` / `a073`):**
   - `binary_ctw_bits` string-prefix recursion accounted for **`54.84%`** of profiled kernel CPU time (`0.2656 s`), followed by `ShardedPhantasma01WM` (`19.35%`), `delta_spans` DP (`12.90%`), and `lexical_scan` (`12.90%`).
