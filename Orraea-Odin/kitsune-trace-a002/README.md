# kitsune-trace a002

Copy of `kitsune-trace` that uses the fixed Kitsune (`kitsune-fst-a002`). The original is unchanged. Package name: `kitsune_trace_a002`.

Fixed by this move, each with a test that fails on the original:
- Programs with more than 64 letters or ranges no longer stop the process.
- Fixed text before a copied letter, and three or more composed stages, give the right output.
- `verify_diamond_confluence` could call such a composed program confluent when it was not, because Kitsune treated different letters as one.

## The confluence checker was rewritten

The original could call a program confluent when it was not:
- It tried one letter for each range the program treats alike, so `a` and `b` in `[a-b]` were never compared.
- After a swap it checked that the same later text is accepted, but not that the later output is the same.

`verify_diamond_confluence` now covers every letter and compares later output too.
- `Confluent` is a proof for the footprint rules you pass in. They must always give the same answer for the same letter, and match the footprints on the events.
- `Accept_Reject_Divergence` and `Output_Divergence` are real differences.
- `State_Divergence` is cautious: it can also reject a program whose two orders give output at different steps and even out later.
- It gives up with `Budget_Exceeded`, never `Confluent`, past `max_states` or the new last parameter `max_work` (default 20 million).
- `pairs_checked` now counts pairs of letters, and `minterm_a` can equal `minterm_b` in a counterexample.

Checked against brute force: 6,000 one-state programs with the same verdict every time, and 5,000 larger ones (3,488 called confluent with no difference on any text of up to 5 letters over a-d; all 1,512 rejections confirmed).

Cost for one check: 8 letters 0.06 -> 0.07 ms; `a-z` 0.006 -> 0.06 ms; 65,536 letters 0.005 -> 4.2 ms.

Speed of a run, `trace_collapse_k8` lazy, 30 runs each: best 1.23 -> 1.28 ms, median 2.00 -> 1.78 ms (level, within noise), same checksum.

Tests, from `Orraea-Odin`: `odin test kitsune-trace-a002/src -o:speed -vet -collection:kitsune_a002=kitsune-fst-a002/src`.
Status: proposed, HOLD. AI-only review.
