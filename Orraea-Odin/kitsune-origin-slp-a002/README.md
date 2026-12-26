# kitsune-origin-slp a002

Copy of `kitsune-origin-slp` that uses the fixed Kitsune (`kitsune-fst-a002`). The original is unchanged. Package name: `kitsune_origin_slp_a002`.

Fixed by this move, each with a test that fails on the original:
- Programs with more than 64 letters or ranges no longer stop the process.
- Fixed text before a copied letter, and three or more composed stages, give the right output and the right origins on compressed text.

`collect_joint_minterms` no longer needs its own workaround for more than 64 predicates.

`dragonfly-x-a002` works with this version without edits: point its `kitsune_origin_slp` collection here and add `kitsune_a002`. Its 10 tests pass that way. Text built with the old package cannot be passed to the new one, because the types differ.

Speed, 100 million letters: compressed scan level with the original (0.5 to 0.8 ms); plain scan about 474 -> 515 ms (mean of 4), same output length.

Tests, from `Orraea-Odin`: `odin test kitsune-origin-slp-a002/src -o:speed -vet -collection:kitsune_a002=kitsune-fst-a002/src`.
Status: proposed, HOLD. AI-only review.
