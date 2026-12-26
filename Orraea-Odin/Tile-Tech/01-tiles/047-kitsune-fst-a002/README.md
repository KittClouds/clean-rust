# kitsune-fst a002

Fixed copy of `kitsune-fst`. The original is unchanged. Package name: `kitsune_fst_a002`, so both can be linked in one program.

| Bug (found by `search-tiles` a001) | Before | Now |
|---|---|---|
| SKF-D1 | More than 64 atoms stopped the program | Any number of atoms and distinct predicates |
| SKF-D2 | The eager path could write the wrong letter (`[b]Echo \| [a-c]Echo` on `c` gave `a`) | Correct |
| SKF-D3 | Fixed text before a copied letter froze that letter (`xb` became `xa`) | Correct |
| SKF-D4 | Three or more composed stages could give wrong output | Correct at any depth, in `expr_equiv` too |
| Found while fixing | A branch that failed on empty input could leave its output behind (`az` instead of `z`) | Correct |

Not a drop-in for code that switches over `Trans_Out_Kind`: there is a new case, `Template`. `kitsune-trace-a002` and `kitsune-origin-slp-a002` handle it with `append_pieces`.

Speed: `lazy_compose_100k`, best of 12: lazy 0.95 -> 0.83 ms, eager 2.97 -> 2.79 ms. On 100 million letters the plain lazy scan is about 8% slower (474 -> 515 ms).

Tests, from `Orraea-Odin`: `odin test kitsune-fst-a002/src -o:speed -vet`. The new ones are in `src/regress_test.odin`; they fail on the original code.
Status: proposed, HOLD. AI-only review.
