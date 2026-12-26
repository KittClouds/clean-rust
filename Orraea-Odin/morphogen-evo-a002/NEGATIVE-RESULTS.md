# `MORPHOGEN-EVO-A002` — Negative Results & Honest Boundaries

1. **`cand_evals` overstates `RANK1` heritability savings and understates `XOR/CIRC` savings:**
   - The uniform `12.85×` `cand_evals` ratio reported in `a001` overstated actual inner cell-op savings on `W5_R1x2A` (**`5.79×`**) and `W7_R1xXO` (**`5.13×`**), overstated `W8_GEN2` (`2.13×` → **`1.28×`**), and drastically understated `W6_XOxCI` (**`101.63×`**) because `RANK1` inner fitting costs ~`100×` more cell ops than `XOR`/`CIRC` LUT fitting.
   - `prim_cell_ops` counts search/admission loop iterations (`fwht_column` `+64`, `trimmed_mean` sort/sum ops), **not** exact CPU cycle latency or post-admission `me_absorb_organ` writes (which execute once per birth). Note also that `mdl_score_calls` ratio is `4.83×`–`5.06×` on `W5..W7`, showing another distinct cost view.

2. **The sole `W8_GEN2` `gen=2` gene (`1/12` seeds) is a `RANK1` self-refinement, not a 3-group law:**
   - Captured verbatim: `W8_GEN2_SAMP gene[5] gen=2 GATE_SGN(p1=4, p2=0) pack=20 B`, where `p1=4` is `PROMOTE(RANK1, XOR)` and `p2=0` is `RANK1`. Genuine recursive Gen-2 speciation still requires a non-coarsenable 3-group target.

3. **Frozen `morphogen-evo-a001` still retains the unpatched `me_evolve_step` commit order by design:**
   - Per preservation rules, `a001` (`090-morphogen-evo`) was **not** modified. Its cross-state rollback seam (`me_rep_register` before `me_absorb_organ`) is documented and repaired here in `a002`.

4. **All `a001` scope limits still apply:** bounded `16×16` integer grammar, `{GATE_SGN, PROMOTE}` only, `W5` evolves `PROMOTE(RANK1, XOR)` (`14 B`) instead of `PROMOTE(RANK1, 2ADIC)` (`13 B`), AI-only self-audit, `proposed` / `HOLD`.
