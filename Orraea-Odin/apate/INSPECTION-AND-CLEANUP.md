# Inspection and cleanup, apate-a001

Done by the same AI that built the package. No human or second reviewer has looked at it.

## Inspected

- The path of every reported number: attack from `scheme`, read back by `way_there`, replayed by `suffer` and `seal`, stored,
  and replayed by the Python checker. Only replays are reported, never the claim of the search.
- What the liar may see: tracker, state and all keys, on purpose. It does not see the die. The trackers never see the key.
- The trackers under attack are the sealed files of `qst-v3`; the build compares their hashes first.
- The two limits, found again from all 65,536 masks by the checker.
- The shape of the stored attacks (signs per tick, ties, wrong ticks per key), after the second build.

## Found and repaired

| Defect | Repair |
|---|---|
| A build switch had the same name as one inside `qst-v3`, so window trials changed V3 too | Renamed; earlier window figures thrown away and measured again |
| 48 unused bytes per stored attack were not checked, 768 changes went unnoticed | They must be zero |
| The gate for the promise forgot that a sign stays four ticks in the window | Formula corrected; the promise itself held |
| The liar missed attacks on `CLIPPED` that exhaustive search found | It now follows the current leader |
| The liar kept near copies of one state and got worse for it | Coarser fingerprint, five states kept instead of three |
| The checker needed 113 seconds | Whole numbers instead of fractions, same 612 values, 18 seconds |
| Build a001 failed, 37 of 39 faults caught: one named a rewritten line, one showed that no test read back a lie on the last tick | Fault updated, test added |
| The README of build a002 said that the four-sign tie is the usual attack on every tracker. Not so at 10 % against V2 and the shield with known sign | Corrected from the stored attacks |
| The README of build a002 said what a known die would cost, which was never measured | Now says it was not tried |
| A debug print was left in gate 3 | Removed |

## Removed

The floor and ceiling on the threshold of V3 (worse than V3), a special case for single signs in the liar, trial scripts.
Both failed ideas are described in the README.

## Run again

Everything, by `build-apate.ps1`, after the last change to code or text. Builds a001 (failed) and a002 (completed, with the
README faults above) stay registered. No measured result changed between a002 and this build.

## Open

- Long attacks are the best found, not proven best. Raising the kept states from five to six fails gate 4, because the
  states then no longer fit in 16 bits; a wider index was not tried. An earlier version of the search found one attack on V3
  that is one tick better (123 instead of 122 wrong with 480 signs).
- Long games were attacked on four episodes, plus one in `trials/window.odin`.
- A liar who knows the die was not played. Neither were single targets or other numbers of signs.
- The checker does not repeat the search, larger small games, or most of the runs with random places.
- Times were taken on a busy machine (`QUIET_HOST_BLOCKED`) and are only a rough guide.
