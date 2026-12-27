# `MNEMOGENESIS-A001` · Negative Results & Honest Boundaries

Standing: `proposed` · Qualification: **`HOLD`** · Review: `ai_only_self_audit`.

1. **The M2 Scholar Out-of-Family Inductive-Bias Tax (`A1`):**
   - Across all 24 adult worlds (which include 6 out-of-family Quadratic shocks), `O2_Scholar` spent **`117,207` total ops** — **`+6,821` MORE ops** than `O0_Virgin` (`110,386` ops)!
   - *Cause:* On in-family + compositional worlds (`adult[0..17]`), `Scholar` beat `Virgin` cleanly (`68,984` vs `84,584`, `-18.5%`). However, on Shock #1 and #2 (before `Quadratic` was discovered), `Scholar` exhaustively searched its expensive 11,200-candidate 2-stage Composed parameter grid before falling back (`48,223` OOF ops vs `25,802` Virgin).
   - *Scientific takeaway:* **M2 generative templates WITHOUT fast M3 falsifier solvers carry a real inductive-bias penalty under out-of-family shocks.** Only **M3 Apprentice** dissolved this tax (`8,182` OOF ops, `8,428` total = `13.1×` faster than Virgin) by falsifying inadequate families in $O(1)$ ops!
2. **Observational Aliasing Trap Discovered During Development (`6*(x^15) + 7` on `D3_BIT6`):**
   - For all $x < 16$, $x \oplus 15 = 15 - x$ is identically affine. An initial affine falsifier set `{2, 5, 13}` (all $< 16$) silently misclassified `6*(x^15) + 7` as `-6*x + 97` (`23/24`).
   - Replaced with full-width bit-spanning falsifiers `{21, 42}` (`0b010101`, `0b101010`), lifting accuracy to `24/24` (`0` silent misses). *Boundary:* any finite non-exhaustive falsifier set can still be fooled by an adversarial single-point exception (consistent with Alkahest `A5` and Mimesis's `1-in-N` lying-wire curve).
3. **Template-Indexed Solver Synthesis (Not Arbitrary Symbolic Inversion):**
   - `mn_mint_solver_for_template` inspects the consolidated RPN skeleton and attaches the matching exact integer solver from 5 supported algebraic families (`AFFINE_2P`, `XOR_SHIFT_7P`, `QUAD_3P`, `ABS_AFF_3P`, `COMPOSE_PEEL`). Arbitrary symbolic solver derivation for unseen higher-degree or non-algebraic operators remains future work.
4. **Declared Finite-Domain Scope & Bounded Incompressible Storage:**
   - Zero-forgetting pre-molt verification is exhaustive over declared finite domains (`D1_GF257 = 257`, `D2_INT128 = 128`, `D3_BIT6 = 64`), not over unbounded $\mathbb{Z}$ (where Lean 4 `S01` provides symbolic proofs for the algebraic identities).
   - On Arena A4's 16 incompressible random LUTs, no consolidation is possible without violating the Pigeonhole Principle; the organism honestly refuses (`16/16`) and bills `514 B` per LUT (`8,224 B` total).
5. **TwinTsugi SEC-DED Header vs. Full-AST Protection (`A5`):**
   - `TwinTsugi_Array_Cell` (`[8,4,4]` SEC-DED) heals 1-bit flips and flags 2-bit bursts inside each generator's 8-nibble metadata header (`gen_id, solver, len, n_params, domain, compose_inner/outer`). Tampering anywhere in the full crystal payload is detected by the live `CBWA v2.5` SHA-256 `Revision_Capable_Crystal`, but per-byte inline healing of the full `Expr_AST` body is not implemented in `a001`.
