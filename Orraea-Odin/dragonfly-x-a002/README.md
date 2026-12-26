# dragonfly-x a002

Fixed copy of `dragonfly-x`. The original is unchanged. Package name: `dragonfly_x_a002`.

| Bug (found by `search-tiles` a001) | Before | Now |
|---|---|---|
| SDX-D1 | Reusing the id of a deleted pattern brought the old pattern back, or made the scan fail | Each insert has its own slot, so a deleted copy stays dead |
| SDX-D2 | `slp_scan_ac` ignored whole-word rules | Rules are applied, and the scan still works on the compressed text (`src/slp_words.odin`) |

Changed behaviour: `dyn_insert` with an id that is still live is now refused with `.Duplicate_Pattern`. Delete it first.

Limits:
- If any pattern is longer than 127 bytes and the set has whole-word rules, the text is expanded first, so `MAX_INPUT_BYTES` applies.
- As before, the same bytes live under two different ids make the scan fail.

Speed: the donor bench is level with the original within run-to-run noise, with identical match hashes.

Tests, from `Orraea-Odin`: `odin test dragonfly-x-a002/src -o:speed -vet -collection:kitsune_origin_slp=kitsune-origin-slp/src -collection:kitsune=kitsune-fst/src`. The new ones are in `src/regress_test.odin`; they fail on the original code.
Status: proposed, HOLD. AI-only review.
