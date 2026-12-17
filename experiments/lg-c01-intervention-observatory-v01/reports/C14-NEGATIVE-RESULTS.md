# Commission 14 Negative Results, Limits & Honest Counterexamples (`a074`–`a082`)

Every failure, baseline limitation, quantization ghost, and partial scope boundary observed in Commission 14 is preserved below without omission:

1. **Missing Pre-GO Seed Script & Partial Literature Coverage (`C14-00` / `a074`):**
   - `exp_ch27_dialectica_unwritten_seed.py` was **unavailable locally** and logged honestly as `UNAVAILABLE_LOCALLY_NOT_TRANSFERRED` without substitution.
   - Expanded Project Gutenberg / Aesop / historical physical-science prose packs were not staged locally (`PREGATE_B_MULTILIT_PARTIAL`); only PSF-2.0 Python 3.13.15 stdlib docstrings (`534` files, `8,033` docs) and the verified 1917 `Book of Jubilees` translation were evaluated, while modern novels under `d:\1Download` stayed strictly banned.
2. **Prefix-Sum `ln` Rounding Drift in `ctw_core_rs` (`C14-01` / `a075`):**
   - An initial Rust `ctw_core_rs` pass using `65,536`-step cumulative `ln` sums accumulated `1.062e-09` absolute difference against `math.lgamma`. Replacing cumulative prefix sums with IEEE-accurate 9-coefficient Lanczos `lgamma_pos` + `/ LN_2` brought relative parity error down to **`5.44e-15`–`6.08e-16`** (1 ULP of magnitude `24,000` -> `1.455e-11` absolute max diff, `0.00e+00` exact at `d=8, n=4096` and `d=10, n=65536`).
   - Adaptive Mirror chose `FLAT` on 1917 *Book of Jubilees* (`saving 892.5224 bits` over always-bifocal), confirming always-bifocal fails on that narrative register.
3. **Matched-Budget Stage-A Gaps & `TypedPPMI` Antonym/Magnitude Hazards (`C14-02` / `a076`):**
   - Across `18` diverse unseen multi-register held-out probes, **`FIRST_ORDER_POSITIONAL_RI`** reached only `5/18` recall@20 (`mean_rank = 878.89`). **`TYPED_SLOT_SECOND_ORDER_PPMI`** improved recall@20 to `9/18` (`mean_rank = 140.00`), yet still ranked `open/close` at rank `549` and `dict/set` at rank `332` (`9/18` outside top-20).
   - Stage A's `read <-> write` Rank-1 proximity (`0.3999`) proved why `METAMORPHA-00` Stage B is mandatory: blind synonym swap would invert polarity (`OPERATIONAL_ANTONYM`). Meanwhile `warm -> heat` (`[2, 8]` vs `[5, 25]`) genuinely failed safe specialization (`MAGNITUDE_VARIANT`, `escape_risk = 3.0`), preventing under-heating substitutions.
4. **Quarantine Version-Space Wrapper Collapse (`C14-03` / `a077`):**
   - Initial `c14_03_worker.py` diagnostic failed `0/12` promotions because `domain_vars(1/2)` collided with simple `4`-variant streams and single-char probes could not separate `(P, '', 'U*')` vs `(P, '', 'FU*')` edge wrappers until 2-char probes were supplied cleanly (charged in `dev_retry_overhead`).
5. **`Narcissus` & Vicious Textbook Catastrophes (`C14-04` / `a078`):**
   - Under `Narcissus`, `8` cyclically citing books amplified a single unverified root testimony; naive voting loses to empirical observation, collapsed properly to `1` effective root testimony by `VINCULUM`.
   - Under the Vicious Textbook (`20/20` right on familiar vessels), blind reliance caused **`20/20` melts (`100%` lethal failure)** on novel coated vessels (`C in [1.1, 1.5]`), prevented completely (`0/20` melts) by bounded `+5 J` probing.
6. **`uint4` Quantization Ghost vs Naive Algebraic Subtraction (`C14-06` / `a080`):**
   - Directly subtracting Turn-2's phase pattern from an already-quantized `uint4` (`512 B`) `Load=28` shard leaked a **`+0.2431 >= 0.14`** Turn-10 quantization ghost (`ghost_leaked = True`), proving naive subtraction leaves live ghosts. Tombstone-Filtered Shard Re-Bundling eliminated all Turn-10 ghosts (`ghost_echo = False`).
   - Meanwhile, an unconstrained `SOMNIUM` Parrot picked `"close when flushed"` (lowest CTW bits) under a flawed narrow internal parser, **shipping a meaning-mutating lie (`ParrotMut = True`)**, and initially `"or" in "before"` substring matching inside `parser_c_strict_boundary` falsely stalled Turn-7 until replaced with `\b`-bounded regex.
