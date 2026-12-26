# `MORPHOGEN-EVO-A001` — Negative Results & Honest Boundaries

1. **`W8_GEN2` collapsed algebraically into `Gen-1` (`gen2 = 0.08`, `1/12` seeds):**
   - `RANK1 · 1[depth ≥ 1] · sgn(f(a ⊕ b))` reduces to `RANK1 · mask(a ⊕ b)` (since `depth_bin(a,b) ≥ 1` is `a ⊕ b` even!), so a single `Gen-1` gene `GATE_SGN(RANK1, XOR)` already captures nearly the whole law (`87.03%`). Testing genuine irreducible Gen-2 speciation requires a 3rd **non-coarsenable** modulator (e.g., `RANK1 · 1[depth ≥ 1] · sgn(CIRCULANT)` where `Z/16Z` and `2-adic` don't collapse cleanly, or a `3`-way product `RANK1 ⊙ XOR ⊙ CIRC`!).
   - Also note: `last_rep` kept the first seed reaching `rep.count == 6` (`W8_GEN2 gene[5]` was `gen=1 GATE_SGN(1,0)`), so the single `gen=2` gene from `gen2_sum=1` was counted in telemetry but not displayed in `evolved_genes`.

2. **`W5_R1x2A` evolved `PROMOTE(RANK1, XOR)` (`14 B`) instead of `PROMOTE(RANK1, 2ADIC)` (`13 B`):**
   - Because `depth_bin(a, b) ≥ 1` is equivalent to `((a ^ b) & 1) == 0`, the slightly richer `16`-bit `XOR` mask (`14 B`) beat `5`-bit `2ADIC` (`13 B`) on `Ω_B` (by fitting one extra random quirk/exception), yielding `98.89%` (`97.60%` when transferred in Epoch 2, vs `98.48%` for fresh de-novo).

3. **Two-parent crossover currently uses 2 universal operators (`GATE_SGN`, `PROMOTE`) on a `16×16` integer domain:**
   - Does not yet include value-valued Hadamard multiplication `P1(a,b) · P2(a,b)` (arbitrary non-binary magnitude modulation), functional composition `P1(P2(a), b)`, or `palindromia` reversible state crossover.
   - `morphogen-evo` is an exploratory prototype demonstrating heritable compositional speciation within a bounded integer algebraic grammar — **not** open-ended biological evolution.

4. **Preserved predecessor bug record (`morphogen-a001` untouched):**
   - Confirmed verbatim that `morphogen-a001` (`089`) lacked full `org.e` backup/restore in `mg_absorb_organ` and ignored `cap_e_add_checked` return value in `mg_reverse_organ`. Both are fixed atomically here and tested via forced `i16` overflow (`rollback_count = 2`). Frozen `089-morphogen` was left unmodified.

5. **Minor Iter-1 fix preserved:** Initial `cli/main.odin` passed `max_gen = 0` for `EVO_HERIT`, disabling its inherited `gen=1` gene, and missed splitting `"    {"` out of `fmt.sbprintf`. Separated `allow_repro: bool` from `max_gen_allowed: u8` and reran end-to-end.
