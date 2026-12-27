# ariadne-a001: inspection and cleanup

Review: the author's own (AI). No human and no second agent has looked. Checker and library have the same author.

## Inspected before building

- `synodia/src/sheet.odin`: the sheet, its rims and which chains harm. The shape is the same here, written for places instead of a graph. Not imported.
- `theseus-a003/src`: machine, physics, healing rule and shortcut. Taken over as ideas: sixteen plain instructions, one hand for a neighbour, a shortcut
  that must give the same digests. Written again for 16-bit words; a Theseus cell has 48 words of 64 bits and asks 32 others, a tile here 128 of 16 and eight.
- Neither donor was changed.

## Found and repaired

- New tiles held the distance 0, which means a light. Every new sheet was full of false lights and even single damaged cells were lost. They start as far now.
- The first rule showed a light only when seen twice and waited half as long. Both cost more than they saved.
- The shortcut was first used with other rules too, whose behaviour it does not know. It must now be switched on, and only for the healing rule.
- The first pilots let Synodia's central healer finish. That hid a healer in charge. Now the tiles finish by themselves everywhere.
- The mark of the sealed file was still Angelia's. The checker noticed.
- The page called healers "mended by their neighbours" even when that was switched off.
- Planted faults, first round: 56 of 60 caught. One did not compile and was planted again. One showed a needless condition in the shortcut, which is gone. For
  arms that reach two tiles a test was missing, for wrong counting a comparison in the checker; both are there now.
- Changes to the pass marks before the final seeds: `GATES.md`.

## Attempts to break it

- `whole` and `healthy` in the library know the right rule. They are used by the shortcut and for counting only. AR-G1 runs without the shortcut and gives the
  same worlds, so no healer gets the right rule from there.
- The checker lives through several hundred worlds from their seeds, with its own assembler and machine, and compares all memory and all damage.
- The page's rule lives through 48 worlds, each by instructions and with its own shortcut.
- Planted faults: `trials/mutants.py` and the receipt.
- Every byte of the sealed file changed in turn, and every shorter length: none missed.

## Unresolved

- The limits in `README.md`.
- The checker does not repeat all trials. The totals of those it does not live through rest on the library and on two identical runs.
- 1.7 % against 2.7 % does not show that breakable rules cost nothing, only that it is little.

Removed: the pilot program, two variants of the rule, pilot output, copies for planted faults.
